// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one lender two deposits in tick two
//  - Full borrow
//  - During borrow lender three deposits into tick one
//  - During borrow lender four deposits into tick two
//  - Full borrow
//  - During borrow lender five deposits into tick two
//  - During borrow lender three exits
//  - During borrow lender six deposits into tick three
//  - During borrow lender five exits
//  - Repay at maturity
//  - All remaining lenders withdraw

contract SecondaryBuyingNewEpochExits is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 depositFour;
        uint256 depositFive;
        uint256 depositSix;
        uint256 firstBorrow;
        uint256 secondBorrow;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOne;
        uint256 balanceLenderTwo;
        uint256 balanceLenderThree;
        uint256 balanceLenderFour;
        uint256 balanceLenderFive;
        uint256 balanceLenderSix;
        uint256 balanceBorrower;
    }

    uint256 startTime;
    uint256 startBalance;
    uint256 expectedAvailableTickThree;
    uint256 expectedAvailableTickFour;
    uint256 swappedAccrualsInterests;
    uint256 tickCurrentToBorrowEquivalent;
    uint256 tickCurrentToBorrowEquivalentExitOne;
    uint256 accrualsExitOne;
    uint256 swappedAccrualsInterestsExitOne;
    uint256 tickCurrentToBorrowEquivalentExitTwo;
    uint256 accrualsExitTwo;
    uint256 swappedAccrualsInterestsExitTwo;
    ActionData actionData;
    VerificationData verificationData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: ONE / 10,
            rateTwo: (11 * ONE) / 100,
            rateThree: (12 * ONE) / 100,
            depositOne: 5e6 * ONE,
            depositTwo: 5e6 * ONE,
            depositThree: 5e6 * ONE,
            depositFour: 5e6 * ONE,
            depositFive: 8e6 * ONE,
            depositSix: 5e6 * ONE,
            firstBorrow: 10e6 * ONE,
            secondBorrow: 10e6 * ONE
        });
        computeExpectedState();

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, lenderFive, startBalance);
        fundAccount(token, lenderSix, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, governance, startBalance);
        setExpectedEndBalances();

        startTime = block.timestamp;
    }

    function test() external {
        // Deposit into two ticks
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(2 hours);

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        // fast forward one hours
        skip(1 hours);

        // Deposit into two ticks
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateOne,
            lender: lenderThree,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositFour,
            rate: actionData.rateTwo,
            lender: lenderFour,
            rcl: rclAddress
        });

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.secondBorrow, borrower: borrower, rcl: rclAddress});

        depositInTick({
            token: token,
            amount: actionData.depositFive,
            rate: actionData.rateTwo,
            lender: lenderFive,
            rcl: rclAddress
        });

        skip(1 hours);

        exit({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderThree,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });

        skip(1 hours);

        depositInTick({
            token: token,
            amount: actionData.depositSix,
            rate: actionData.rateThree,
            lender: lenderSix,
            rcl: rclAddress
        });

        exit({lender: lenderFive, rcl: rclAddress, positionId: 4});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFive,
            account: lenderFive,
            token: token,
            errorMargin: 10
        });

        skip(10 weeks - 3 hours);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 21e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFour,
            account: lenderFour,
            token: token,
            errorMargin: 10
        });

        withdraw({lender: lenderSix, rcl: rclAddress, positionId: 5});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderSix,
            account: lenderSix,
            token: token,
            errorMargin: 10
        });
        assertEmptyCustodian(custodian, 10);
    }

    function setExpectedEndBalances() internal {
        verificationData.balanceCustodian = 0;
        verificationData.balanceLenderOne =
            startBalance +
            accrualsFor(actionData.depositOne, 10 weeks, actionData.rateOne);

        verificationData.balanceLenderTwo =
            startBalance +
            accrualsFor(actionData.depositTwo, 10 weeks, actionData.rateTwo);

        verificationData.balanceLenderThree =
            startBalance -
            actionData.depositThree +
            tickCurrentToBorrowEquivalentExitOne +
            accrualsExitOne -
            swappedAccrualsInterestsExitOne;

        verificationData.balanceLenderFour =
            startBalance +
            accrualsFor(actionData.depositFour, 10 weeks - 1 hours, actionData.rateTwo);

        verificationData.balanceLenderFive =
            startBalance -
            actionData.depositFive +
            tickCurrentToBorrowEquivalentExitTwo +
            accrualsExitTwo -
            swappedAccrualsInterestsExitTwo +
            (actionData.depositFive - tickCurrentToBorrowEquivalentExitOne - accrualsExitOne);

        verificationData.balanceLenderSix =
            startBalance +
            accrualsFor(
                tickCurrentToBorrowEquivalentExitTwo + accrualsExitTwo,
                10 weeks - 3 hours,
                actionData.rateThree
            );
    }

    function computeExpectedState() internal {
        // calculate exected values
        uint256 currentValueToEndOfLoanMultiplierExitOne = RAY +
            accrualsFor(RAY, 10 weeks - 2 hours, actionData.rateTwo);

        uint256 endOfLoanBorrowEquivalentExitOne = accrualsFor(
            actionData.depositThree,
            10 weeks - 2 hours,
            actionData.rateOne
        ) + actionData.depositThree;

        tickCurrentToBorrowEquivalentExitOne = endOfLoanBorrowEquivalentExitOne.div(
            currentValueToEndOfLoanMultiplierExitOne,
            RAY
        );

        accrualsExitOne = accrualsFor(actionData.depositThree, 1 hours, actionData.rateOne);
        swappedAccrualsInterestsExitOne = accrualsFor(accrualsExitOne, 10 weeks - 2 hours, actionData.rateTwo);

        uint256 endOfLoanBorrowEquivalentExitTwo = accrualsFor(
            tickCurrentToBorrowEquivalentExitOne + accrualsExitOne,
            10 weeks - 3 hours,
            actionData.rateTwo
        ) +
            tickCurrentToBorrowEquivalentExitOne +
            accrualsExitOne;

        uint256 currentValueToEndOfLoanMultiplierExitTwo = RAY +
            accrualsFor(RAY, 10 weeks - 3 hours, actionData.rateThree);

        tickCurrentToBorrowEquivalentExitTwo = endOfLoanBorrowEquivalentExitTwo.div(
            currentValueToEndOfLoanMultiplierExitTwo,
            RAY
        );

        accrualsExitTwo = accrualsFor(
            tickCurrentToBorrowEquivalentExitOne + accrualsExitOne,
            1 hours,
            actionData.rateTwo
        );

        swappedAccrualsInterestsExitTwo = accrualsFor(accrualsExitTwo, 10 weeks - 3 hours, actionData.rateThree);
    }
}
