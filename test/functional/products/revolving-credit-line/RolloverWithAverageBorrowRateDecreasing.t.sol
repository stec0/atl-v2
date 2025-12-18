// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits
//  - Full borrow
//  - Lender two deposits lower rate
//  - Rollover

contract RolloverWithAverageBorrowRateDecreasing is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRateOne;
        uint256 depositRateTwo;
        uint256 depositOne;
        uint256 depositTwo;
    }

    uint256 startTime;
    uint256 startBalance;
    ActionData actionData;
    uint256[] rates;
    uint256 borrowedBuyingTick;
    uint256 accrualsExitOne;
    uint256 futureInterestOnExitAccruals;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            depositRateOne: (2 * ONE) / 10,
            depositRateTwo: ONE / 10,
            depositOne: 5e6 * ONE,
            depositTwo: 10e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, borrower, startBalance);

        startTime = block.timestamp;
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleEarlyRepayEnabled();
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleRolloverEnabled();
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.depositRateOne,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(10);

        borrowFromRcl({amount: actionData.depositOne, borrower: borrower, rcl: rclAddress});

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.depositRateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });
        skip(loanDuration);

        rollover({borrower: borrower, rcl: rclAddress, token: token, newBorrowAmount: 0, toBePaidByBorrower: 0});
        skip(loanDuration);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});

        uint256 accrualsFirstLoan = accrualsForUp(actionData.depositOne, loanDuration, actionData.depositRateOne);

        assertErc20Balance({
            expectedBalance: startBalance + accrualsFirstLoan,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(actionData.depositOne + accrualsFirstLoan, loanDuration, actionData.depositRateTwo),
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                accrualsForUp(actionData.depositOne, loanDuration, actionData.depositRateOne) -
                accrualsForUp(actionData.depositOne + accrualsFirstLoan, loanDuration, actionData.depositRateTwo),
            account: borrower,
            token: token,
            errorMargin: 100
        });

        assertEmptyCustodian(custodian, 10);
    }
}
