// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one
//  - Full borrow
//  - Lender two deposits in tick one
//  - Lender one exits
//  - Repay at maturity
//  - Full borrow
//  - Lender two exits
//  - Repay at maturity
//  - Everyone withdraws

contract IntraTickExitsMultipleCycles is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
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
    uint256 secondBorrow;
    ActionData actionData;
    VerificationData verificationData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: ONE / 10,
            depositOne: 11e6 * ONE,
            depositTwo: 12e6 * ONE,
            depositThree: 13e6 * ONE,
            firstBorrow: 10e6 * ONE
        });
        computeExpectedState();

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, governance, startBalance);
        fundAccount(token, custodian, 0);
        setExpectedEndBalances();

        startTime = block.timestamp;
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(2 hours);

        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.rateOne,
            lender: lenderTwo,
            rcl: rclAddress
        });

        skip(1 hours);

        // Lender one exits
        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        skip(10 weeks - 1 hours);
        uint256 expectedInterestDueFirstBorrow = accrualsFor(actionData.firstBorrow, 10 weeks, actionData.rateOne);

        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: actionData.firstBorrow + expectedInterestDueFirstBorrow
        });

        borrowFromRcl({amount: secondBorrow, borrower: borrower, rcl: rclAddress});
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateOne,
            lender: lenderThree,
            rcl: rclAddress
        });

        skip(2 hours);

        // Lenders two exits
        exit({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        skip(10 weeks - 2 hours);

        uint256 expectedInterestSecondBorrow = accrualsFor(secondBorrow, 10 weeks, actionData.rateOne);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: secondBorrow + expectedInterestSecondBorrow});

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
        verificationData.balanceLenderOne = startBalance + accrualsExitOne - swappedAccrualsInterestsExitOne;
        verificationData.balanceLenderTwo =
            startBalance +
            accrualsFor(actionData.firstBorrow, 10 weeks - 1 hours, actionData.rateOne) +
            swappedAccrualsInterestsExitOne +
            accrualsExitTwo -
            swappedAccrualsInterestsExitTwo;

        verificationData.balanceLenderThree =
            startBalance +
            accrualsFor(secondBorrow, 10 weeks - 2 hours, actionData.rateOne) +
            swappedAccrualsInterestsExitTwo;
    }

    function computeExpectedState() internal {
        tickCurrentToBorrowEquivalentExitOne = actionData.firstBorrow;
        accrualsExitOne = accrualsFor(actionData.firstBorrow, 1 hours, actionData.rateOne);
        swappedAccrualsInterestsExitOne = accrualsFor(accrualsExitOne, 10 weeks - 1 hours, actionData.rateOne);

        uint256 firstBorrowRemainingAccruals = accrualsFor(
            actionData.firstBorrow,
            10 weeks - 1 hours,
            actionData.rateOne
        );

        secondBorrow = actionData.depositTwo + firstBorrowRemainingAccruals;
        accrualsExitTwo = accrualsFor(secondBorrow, 2 hours, actionData.rateOne);
        swappedAccrualsInterestsExitTwo = accrualsFor(accrualsExitTwo, 10 weeks - 2 hours, actionData.rateOne);
    }
}
