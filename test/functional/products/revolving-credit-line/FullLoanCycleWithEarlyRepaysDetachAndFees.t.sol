// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one lender two deposits in tick two
//  - Full borrow
//  - During borrow lender three deposits into tick one
//  - During borrow lender four deposits into tick two
//  - Partial borrow
//  - Lender three detaches
//  - Early repay
//  - All lenders withdraw

contract FullLoanCycleWithEarlyRepaysDetachAndFees is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRate;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 depositFour;
        uint256 firstBorrow;
        uint256 secondBorrow;
    }

    uint256 startTime;
    uint256 startBalance;
    ActionData actionData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            depositRate: ONE / 10,
            depositOne: 5e6 * ONE,
            depositTwo: 5e6 * ONE,
            depositThree: 5e6 * ONE,
            depositFour: 5e6 * ONE,
            firstBorrow: 2 * 5e6 * ONE,
            secondBorrow: 5e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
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
            loanDuration - repaymentPeriod - 3 * randomTimeDelta - 1
        );
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.depositRate,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(randomTimeDelta);

        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.depositRate,
            lender: lenderTwo,
            rcl: rclAddress
        });

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        skip(randomTimeDelta);

        // Deposit into two ticks
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.depositRate,
            lender: lenderThree,
            rcl: rclAddress
        });
        skip(randomTimeDelta);

        depositInTick({
            token: token,
            amount: actionData.depositFour,
            rate: actionData.depositRate,
            lender: lenderFour,
            rcl: rclAddress
        });

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.secondBorrow, borrower: borrower, rcl: rclAddress});

        detach({lender: lenderThree, rcl: rclAddress, positionId: 2});

        skip(timeDeltaToEarlyRepay);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 21e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(
                    actionData.depositOne,
                    timeDeltaToEarlyRepay + 2 * randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(
                    actionData.depositTwo,
                    timeDeltaToEarlyRepay + 2 * randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(actionData.depositThree / 2, timeDeltaToEarlyRepay, actionData.depositRate),
            account: lenderThree,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(actionData.depositFour / 2, timeDeltaToEarlyRepay, actionData.depositRate),
            account: lenderFour,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                accrualsForUp(
                    actionData.firstBorrow,
                    timeDeltaToEarlyRepay + 2 * randomTimeDelta,
                    actionData.depositRate
                ) -
                accrualsForUp(actionData.secondBorrow, timeDeltaToEarlyRepay, actionData.depositRate),
            account: borrower,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }
}
