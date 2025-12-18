// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Three ticks with one lender each
//  - Full borrow
//  - During borrow liquidity gets added to one new ticks (above highest active one)
//  - Two lenders exit
//  - Repay at maturity
//  - Full borrow
//  - Repay at maturity
//  - Lenders withdraw

contract TwoLoanCyclesWithExits is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 rateFour;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 depositFour;
        uint256 firstBorrow;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOne;
        uint256 balanceLenderTwo;
        uint256 balanceLenderThree;
        uint256 balanceLenderFour;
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
            rateFour: (13 * ONE) / 100,
            depositOne: 4e6 * ONE,
            depositTwo: 4e6 * ONE,
            depositThree: 4e6 * ONE,
            depositFour: 12e6 * ONE,
            firstBorrow: 12e6 * ONE
        });
        computeExpectedState();

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
        setExpectedEndBalances();

        startTime = block.timestamp;
    }

    function test() external {
        // Deposit in three new ticks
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
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        // fast forward one hours
        skip(1 hours);
        // Deposit in two new ticks
        depositInTick({
            token: token,
            amount: actionData.depositFour,
            rate: actionData.rateFour,
            lender: lenderFour,
            rcl: rclAddress
        });

        // Lender one exits
        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        // Lender two exits
        exit({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        skip(10 weeks - 1 hours);

        // Borrower repays
        uint256 expectedInterestDue = ((actionData.depositOne * 10 weeks) / SECONDS_PER_YEAR).mul(
            actionData.rateOne,
            ONE
        ) +
            ((actionData.depositTwo * 10 weeks) / SECONDS_PER_YEAR).mul(actionData.rateTwo, ONE) +
            ((actionData.depositThree * 10 weeks) / SECONDS_PER_YEAR).mul(actionData.rateThree, ONE);
        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: actionData.firstBorrow + expectedInterestDue
        });

        // Borrower borrows all liquidity again
        borrowFromRcl({
            amount: expectedAvailableTickFour + expectedAvailableTickThree,
            borrower: borrower,
            rcl: rclAddress
        });

        // Borrower repays
        skip(10 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 13e10 * ONE});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderThree,
            account: lenderThree,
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
        verificationData.balanceLenderTwo =
            startBalance -
            actionData.depositTwo +
            tickCurrentToBorrowEquivalentExitTwo +
            accrualsExitTwo -
            swappedAccrualsInterestsExitTwo;
        uint256 expectedYieldFirstCycleTickThree = ((actionData.depositThree * 10 weeks) / SECONDS_PER_YEAR).mul(
            actionData.rateThree,
            ONE
        );
        verificationData.balanceLenderThree =
            startBalance +
            expectedYieldFirstCycleTickThree +
            (((actionData.depositThree + expectedYieldFirstCycleTickThree) * 10 weeks) / SECONDS_PER_YEAR).mul(
                actionData.rateThree,
                ONE
            );

        uint256 expectedYieldFirstCycleTickFour = accrualsFor(
            tickCurrentToBorrowEquivalent + accrualsExitOne + accrualsExitTwo,
            10 weeks - 1 hours,
            actionData.rateFour
        );

        verificationData.balanceLenderFour =
            startBalance +
            expectedYieldFirstCycleTickFour +
            accrualsFor(expectedYieldFirstCycleTickFour + actionData.depositFour, 10 weeks, actionData.rateFour);

        verificationData.balanceBorrower = 0;
    }

    function computeExpectedState() internal {
        // calculate exected values
        uint256 currentValueToEndOfLoanMultiplier = RAY + accrualsFor(RAY, 10 weeks - 1 hours, actionData.rateFour);

        uint256 endOfLoanBorrowEquivalentExitOne = accrualsFor(
            actionData.depositOne,
            10 weeks - 1 hours,
            actionData.rateOne
        ) + actionData.depositOne;

        uint256 endOfLoanBorrowEquivalentExitTwo = accrualsFor(
            actionData.depositTwo,
            10 weeks - 1 hours,
            actionData.rateTwo
        ) + actionData.depositTwo;

        tickCurrentToBorrowEquivalentExitOne = endOfLoanBorrowEquivalentExitOne.div(
            currentValueToEndOfLoanMultiplier,
            RAY
        );
        tickCurrentToBorrowEquivalentExitTwo = endOfLoanBorrowEquivalentExitTwo.div(
            currentValueToEndOfLoanMultiplier,
            RAY
        );

        tickCurrentToBorrowEquivalent = tickCurrentToBorrowEquivalentExitOne + tickCurrentToBorrowEquivalentExitTwo;

        accrualsExitOne = accrualsFor(actionData.depositOne, 1 hours, actionData.rateOne);

        accrualsExitTwo = accrualsFor(actionData.depositTwo, 1 hours, actionData.rateTwo);

        swappedAccrualsInterestsExitOne = accrualsFor(accrualsExitOne, 10 weeks - 1 hours, actionData.rateFour);

        swappedAccrualsInterestsExitTwo = accrualsFor(accrualsExitTwo, 10 weeks - 1 hours, actionData.rateFour);

        swappedAccrualsInterests = swappedAccrualsInterestsExitOne + swappedAccrualsInterestsExitTwo;

        expectedAvailableTickThree =
            accrualsFor(actionData.depositThree, 10 weeks, actionData.rateThree) +
            actionData.depositThree;

        expectedAvailableTickFour =
            swappedAccrualsInterests +
            actionData.depositFour +
            accrualsFor(tickCurrentToBorrowEquivalent, 10 weeks - 1 hours, actionData.rateFour);
    }
}
