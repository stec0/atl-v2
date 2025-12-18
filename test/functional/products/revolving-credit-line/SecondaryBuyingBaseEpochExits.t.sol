// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Two ticks with one lender each (lender one and lender two)
//  - Borrow full first tick
//  - During borrow lender one exits into lender two
//  - During borrow lender three deposits into new tick
//  - During borrow lender two exits into lender three
//  - Repay at maturity
//  - Lenders three withdraws

contract SecondaryBuyingBaseEpochExits is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 firstBorrow;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOne;
        uint256 balanceLenderTwo;
        uint256 balanceLenderThree;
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
            depositOne: 10e6 * ONE,
            depositTwo: 13e6 * ONE,
            depositThree: 14e6 * ONE,
            firstBorrow: 10e6 * ONE
        });
        computeExpectedState();

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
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

        // lender one exits
        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        // New deposit by lender three
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        skip(0.5 hours);

        // Lender two exits
        exit({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        // Borrower repays
        uint256 expextedInterestDue = accrualsFor(actionData.depositOne, 10 weeks, actionData.rateOne);
        skip(10 weeks - 1.5 hours);
        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: actionData.firstBorrow + expextedInterestDue
        });

        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderThree,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }

    function setExpectedEndBalances() internal {
        verificationData.balanceCustodian = 0;
        verificationData.balanceLenderOne =
            startBalance -
            actionData.depositOne +
            tickCurrentToBorrowEquivalentExitOne +
            accrualsExitOne -
            swappedAccrualsInterestsExitOne;

        uint256 withdrawable = actionData.depositTwo - tickCurrentToBorrowEquivalentExitOne - accrualsExitOne;
        verificationData.balanceLenderTwo =
            startBalance -
            actionData.depositTwo +
            tickCurrentToBorrowEquivalentExitTwo +
            accrualsExitTwo -
            swappedAccrualsInterestsExitTwo +
            withdrawable;
        verificationData.balanceLenderThree =
            startBalance +
            accrualsFor(
                tickCurrentToBorrowEquivalentExitTwo + accrualsExitTwo,
                10 weeks - 1.5 hours,
                actionData.rateThree
            );
    }

    function computeExpectedState() internal {
        // calculate exected values
        uint256 currentValueToEndOfLoanMultiplierExitOne = RAY +
            accrualsFor(RAY, 10 weeks - 1 hours, actionData.rateTwo);

        uint256 endOfLoanBorrowEquivalentExitOne = accrualsFor(
            actionData.depositOne,
            10 weeks - 1 hours,
            actionData.rateOne
        ) + actionData.depositOne;

        tickCurrentToBorrowEquivalentExitOne = endOfLoanBorrowEquivalentExitOne.div(
            currentValueToEndOfLoanMultiplierExitOne,
            RAY
        );

        accrualsExitOne = accrualsFor(actionData.depositOne, 1 hours, actionData.rateOne);
        swappedAccrualsInterestsExitOne = accrualsFor(accrualsExitOne, 10 weeks - 1 hours, actionData.rateTwo);

        uint256 endOfLoanBorrowEquivalentExitTwo = accrualsFor(
            tickCurrentToBorrowEquivalentExitOne + accrualsExitOne,
            10 weeks - 1.5 hours,
            actionData.rateTwo
        ) +
            tickCurrentToBorrowEquivalentExitOne +
            accrualsExitOne;

        uint256 currentValueToEndOfLoanMultiplierExitTwo = RAY +
            accrualsFor(RAY, 10 weeks - 1.5 hours, actionData.rateThree);

        tickCurrentToBorrowEquivalentExitTwo = endOfLoanBorrowEquivalentExitTwo.div(
            currentValueToEndOfLoanMultiplierExitTwo,
            RAY
        );

        accrualsExitTwo = accrualsFor(
            tickCurrentToBorrowEquivalentExitOne + accrualsExitOne,
            0.5 hours,
            actionData.rateTwo
        );

        swappedAccrualsInterestsExitTwo = accrualsFor(accrualsExitTwo, 10 weeks - 1.5 hours, actionData.rateThree);
    }
}
