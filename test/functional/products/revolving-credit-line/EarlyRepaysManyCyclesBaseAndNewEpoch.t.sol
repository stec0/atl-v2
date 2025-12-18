// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits
//  - Full borrow
//  - Lender two deposits
//  - Full borrow
//  - Early repay
//  - Full borrow
//  - Lender three deposits
//  - Full borrow
//  - Early repay

contract EarlyRepaysManyCyclesBaseAndNewEpoch is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRate;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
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
            depositThree: 5e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, borrower, startBalance);

        startTime = block.timestamp;
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleEarlyRepayEnabled();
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

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        skip(timeDeltaToEarlyRepay);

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
                actionData.depositOne,
                loanDuration - timeDeltaToEarlyRepay - randomTimeDelta,
                actionData.depositRate
            );

        borrowFromRcl({
            amount: actionData.depositOne +
                actionData.depositTwo +
                accrualsBaseEpochFirstBorrow +
                accrualsNewEpochFirstBorrow -
                10,
            borrower: borrower,
            rcl: rclAddress
        });
        skip(randomTimeDelta);

        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.depositRate,
            lender: lenderThree,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.depositThree, borrower: borrower, rcl: rclAddress});

        skip(timeDeltaToEarlyRepay);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 110e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsBaseEpochFirstBorrow +
                accrualsForUp(
                    actionData.depositOne + accrualsBaseEpochFirstBorrow,
                    timeDeltaToEarlyRepay + randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsNewEpochFirstBorrow +
                accrualsForUp(
                    actionData.depositOne + accrualsNewEpochFirstBorrow,
                    timeDeltaToEarlyRepay + randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsFor(actionData.depositThree, timeDeltaToEarlyRepay, actionData.depositRate),
            account: lenderThree,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                accrualsBaseEpochFirstBorrow -
                accrualsForUp(
                    actionData.depositOne + accrualsBaseEpochFirstBorrow,
                    timeDeltaToEarlyRepay + randomTimeDelta,
                    actionData.depositRate
                ) -
                accrualsNewEpochFirstBorrow -
                accrualsForUp(
                    actionData.depositOne + accrualsNewEpochFirstBorrow,
                    timeDeltaToEarlyRepay + randomTimeDelta,
                    actionData.depositRate
                ) -
                accrualsFor(actionData.depositThree, timeDeltaToEarlyRepay, actionData.depositRate),
            account: borrower,
            token: token,
            errorMargin: 15
        });

        assertEmptyCustodian(custodian, 15);
    }
}
