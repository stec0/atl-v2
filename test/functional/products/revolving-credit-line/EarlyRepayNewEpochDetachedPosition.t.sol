// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one
//  - Full borrow
//  - Lender two deposits in tick one
//  - Partial borrow
//  - Lender two detaches
//  - Early repay
//  - Lender one withdraws
//  - Lender two withdraws

contract EarlyRepayNewEpochDetachedPosition is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRate;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 firstBorrow;
        uint256 secondBorrow;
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
            firstBorrow: 5e6 * ONE,
            secondBorrow: 3e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, governance, startBalance);

        startTime = block.timestamp;
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleEarlyRepayEnabled();
    }

    function test(uint256 randomTimeDelta, uint256 timeDeltaToEarlyRepay) external {
        randomTimeDelta = bound(randomTimeDelta, 1, 1 days);
        timeDeltaToEarlyRepay = bound(
            timeDeltaToEarlyRepay,
            1,
            loanDuration - repaymentPeriod - 2 * randomTimeDelta - 1
        );

        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.depositRate,
            lender: lenderOne,
            rcl: rclAddress
        });
        skip(10);

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        skip(randomTimeDelta);

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.depositRate,
            lender: lenderTwo,
            rcl: rclAddress
        });
        skip(randomTimeDelta);

        borrowFromRcl({amount: actionData.secondBorrow, borrower: borrower, rcl: rclAddress});

        detach({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        skip(timeDeltaToEarlyRepay);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(actionData.depositOne, loanDuration, actionData.depositRate) -
                accrualsForUp(
                    actionData.depositOne,
                    loanDuration - timeDeltaToEarlyRepay - 2 * randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(actionData.secondBorrow, loanDuration - randomTimeDelta, actionData.depositRate) -
                accrualsForUp(
                    actionData.secondBorrow,
                    loanDuration - timeDeltaToEarlyRepay - randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                (accrualsForUp(actionData.depositOne, loanDuration, actionData.depositRate) -
                    accrualsForUp(
                        actionData.depositOne,
                        loanDuration - timeDeltaToEarlyRepay - 2 * randomTimeDelta,
                        actionData.depositRate
                    )) -
                (accrualsForUp(actionData.secondBorrow, loanDuration - randomTimeDelta, actionData.depositRate) -
                    accrualsForUp(
                        actionData.secondBorrow,
                        loanDuration - timeDeltaToEarlyRepay - randomTimeDelta,
                        actionData.depositRate
                    )),
            account: borrower,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }
}
