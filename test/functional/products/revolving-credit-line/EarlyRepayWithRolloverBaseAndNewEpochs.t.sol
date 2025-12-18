// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits
//  - Full borrow
//  - Lender two deposits
//  - Early Rollover (partial repay with extending maturity)
//  - Early repay
//  - Withdrawals

contract EarlyRepayWithRolloverBaseAndNewEpochs is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRate;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 newBorrowAmount;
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
            depositRate: (2 * ONE) / 10,
            depositOne: 5e6 * ONE,
            depositTwo: 5e6 * ONE,
            newBorrowAmount: 5e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, borrower, startBalance);

        startTime = block.timestamp;
        vm.startPrank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleEarlyRepayEnabled();
        RevolvingCreditLine(rclAddress).toggleRolloverEnabled();
        vm.stopPrank();
    }

    function test(uint256 randomTimeDelta, uint256 timeDeltaToEarlyRepay) external {
        randomTimeDelta = bound(randomTimeDelta, 1, 1 days);
        timeDeltaToEarlyRepay = bound(timeDeltaToEarlyRepay, 1, loanDuration - repaymentPeriod - randomTimeDelta - 1);

        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.depositRate,
            lender: lenderOne,
            rcl: rclAddress
        });
        skip(10);
        borrowFromRcl({amount: actionData.depositOne, borrower: borrower, rcl: rclAddress});
        skip(randomTimeDelta);

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.depositRate,
            lender: lenderTwo,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.depositTwo, borrower: borrower, rcl: rclAddress});

        skip(timeDeltaToEarlyRepay);

        rollover({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            newBorrowAmount: actionData.newBorrowAmount,
            toBePaidByBorrower: 10e6 * ONE
        });

        skip(timeDeltaToEarlyRepay);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 10e6 * ONE});

        uint256 accrualsBaseEpochFirstBorrow = accrualsForUp(
            actionData.depositOne,
            loanDuration,
            actionData.depositRate
        ) -
            accrualsForUp(
                actionData.depositOne,
                loanDuration - timeDeltaToEarlyRepay - randomTimeDelta,
                actionData.depositRate
            );
        uint256 accrualsNewEpochFirstBorrow = accrualsForUp(
            actionData.depositTwo,
            loanDuration - randomTimeDelta,
            actionData.depositRate
        ) -
            accrualsForUp(
                actionData.depositTwo,
                loanDuration - timeDeltaToEarlyRepay - randomTimeDelta,
                actionData.depositRate
            );

        uint256 borrowProportionLenderOne = (actionData.depositOne + accrualsBaseEpochFirstBorrow).divUp(
            actionData.depositOne + actionData.depositTwo + accrualsBaseEpochFirstBorrow + accrualsNewEpochFirstBorrow
        );

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});

        // TBD is precision too concerning here
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsBaseEpochFirstBorrow +
                borrowProportionLenderOne.mulUp(
                    accrualsForUp(actionData.newBorrowAmount, timeDeltaToEarlyRepay, actionData.depositRate)
                ),
            account: lenderOne,
            token: token,
            errorMargin: 1000000
        });

        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsNewEpochFirstBorrow +
                (ONE - borrowProportionLenderOne).mulUp(
                    accrualsForUp(actionData.newBorrowAmount, timeDeltaToEarlyRepay, actionData.depositRate)
                ),
            account: lenderTwo,
            token: token,
            errorMargin: 1000000
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                accrualsBaseEpochFirstBorrow -
                accrualsNewEpochFirstBorrow -
                accrualsForUp(actionData.newBorrowAmount, timeDeltaToEarlyRepay, actionData.depositRate),
            account: borrower,
            token: token,
            errorMargin: 100
        });

        assertEmptyCustodian(custodian, 10);
    }
}
