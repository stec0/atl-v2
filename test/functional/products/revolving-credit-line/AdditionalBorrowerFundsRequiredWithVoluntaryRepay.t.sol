// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Three ticks with one lender each
//  - Full borrow
//  - LenderOne opts out
//  - Rollover loan fully with repay partly covered by new borrow partly with funds sent by borrower voluntarily and required

contract AdditionalBorrowerFundsRequiredWithVoluntaryRepay is RevolvingCreditLineDeployment {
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

    uint256 startTime;
    uint256 startBalance;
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
            depositThree: 6e6 * ONE,
            firstBorrow: 12e6 * ONE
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

        optOut({lender: lenderOne, rcl: rclAddress, positionId: 0});

        skip(loanDuration);

        uint256 toBeRepaid = accrualsForUp(actionData.depositOne, loanDuration, actionData.rateOne) +
            accrualsForUp(actionData.depositTwo, loanDuration, actionData.rateTwo) +
            accrualsForUp(
                actionData.firstBorrow - actionData.depositOne - actionData.depositTwo,
                loanDuration,
                actionData.rateThree
            ) +
            actionData.firstBorrow;

        uint256 availableFundsAfterBorrow = actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow;

        uint256 accruals = accrualsForUp(actionData.depositOne, loanDuration, actionData.rateOne) +
            accrualsForUp(actionData.depositTwo, loanDuration, actionData.rateTwo) +
            accrualsForUp(
                actionData.firstBorrow - actionData.depositOne - actionData.depositTwo,
                loanDuration,
                actionData.rateThree
            );

        uint256 requiredRepay = accruals + actionData.depositOne - availableFundsAfterBorrow;

        uint256 voluntaryRepay = actionData.depositTwo;

        rollover({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            newBorrowAmount: toBeRepaid - (requiredRepay + voluntaryRepay),
            toBePaidByBorrower: requiredRepay + voluntaryRepay
        });

        uint256 custodianBalance;

        custodianBalance =
            actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow +
            (requiredRepay + voluntaryRepay);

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
            expectedBalance: startBalance + actionData.firstBorrow - (requiredRepay + voluntaryRepay),
            account: borrower,
            token: token,
            errorMargin: 10
        });
    }
}
