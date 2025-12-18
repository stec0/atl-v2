// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import 'src/products/RevolvingCreditLines/RevolvingCreditLine.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Three ticks with one lender each
//  - Full borrow
//  - Rollover loan fully with repay covered by newly borrowed and addtional funds borrowed

contract RolloverLoanWithAdditionalBorrow is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 firstBorrow;
        uint256 additionalBorrow;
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

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: ONE / 10,
            rateTwo: (11 * ONE) / 100,
            rateThree: (12 * ONE) / 100,
            depositOne: 4e6 * ONE,
            depositTwo: 4e6 * ONE,
            depositThree: 10e6 * ONE,
            firstBorrow: 12e6 * ONE,
            additionalBorrow: 2e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        startTime = block.timestamp;
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleRolloverEnabled();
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

        skip(loanDuration);

        uint256 newBorrowToCoverRepay = accrualsForUp(actionData.depositOne, loanDuration, actionData.rateOne) +
            accrualsForUp(actionData.depositTwo, loanDuration, actionData.rateTwo) +
            accrualsForUp(
                actionData.firstBorrow - actionData.depositOne - actionData.depositTwo,
                loanDuration,
                actionData.rateThree
            ) +
            actionData.firstBorrow;

        rollover({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            newBorrowAmount: newBorrowToCoverRepay + actionData.additionalBorrow,
            toBePaidByBorrower: 0
        });

        uint256 custodianBalance;

        custodianBalance =
            actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow -
            actionData.additionalBorrow;

        assertErc20Balance({expectedBalance: custodianBalance, account: custodian, token: token, errorMargin: 10});

        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositThree,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance + actionData.firstBorrow + actionData.additionalBorrow,
            account: borrower,
            token: token,
            errorMargin: 10
        });
    }
}
