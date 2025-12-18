// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one
//  - Full borrow
//  - Lender two deposits in tick two
//  - Full borrow
//  - During borrow lender three deposits into another tick
//  - Lender two exits
//  - Early repay
//  - All lenders withdraw

contract EarlyRepayWithNewEpochExit is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 depositRate;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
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
            depositThree: 50e6 * ONE,
            firstBorrow: 5e6 * ONE,
            secondBorrow: 5e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, governance, startBalance);

        startTime = block.timestamp;
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleEarlyRepayEnabled();
        for (uint256 i; i < (maxRate - minRate) / rateSpacing; ++i) {
            rates.push(minRate + i * rateSpacing);
        }
    }

    function test(uint256 randomTimeDelta, uint256 timeDeltaToEarlyRepay, uint256 exitRateIndex) external {
        randomTimeDelta = bound(randomTimeDelta, 1, 1 days);
        timeDeltaToEarlyRepay = bound(
            timeDeltaToEarlyRepay,
            1,
            loanDuration - repaymentPeriod - 3 * randomTimeDelta - 1
        );
        exitRateIndex = bound(exitRateIndex, 0, 19);

        uint256 currentValueToEndOfLoanMultiplierExitOne = RAY +
            accrualsFor(RAY, loanDuration - 3 * randomTimeDelta, rates[exitRateIndex]);

        uint256 futureValueOfBorrowedAmount = accrualsFor(
            actionData.depositTwo,
            loanDuration - 3 * randomTimeDelta,
            actionData.depositRate
        ) + actionData.depositTwo;

        borrowedBuyingTick = futureValueOfBorrowedAmount.divUp(currentValueToEndOfLoanMultiplierExitOne, RAY);
        accrualsExitOne = accrualsFor(actionData.depositTwo, 2 * randomTimeDelta, actionData.depositRate);
        futureInterestOnExitAccruals = accrualsFor(
            accrualsExitOne,
            loanDuration - 3 * randomTimeDelta,
            rates[exitRateIndex]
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

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.secondBorrow, borrower: borrower, rcl: rclAddress});
        skip(randomTimeDelta);

        // Deposit into two ticks
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: rates[exitRateIndex],
            lender: lenderThree,
            rcl: rclAddress
        });
        skip(randomTimeDelta);
        exit({lender: lenderTwo, rcl: rclAddress, positionId: 1});

        skip(timeDeltaToEarlyRepay);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsForUp(
                    actionData.depositOne,
                    timeDeltaToEarlyRepay + 3 * randomTimeDelta,
                    actionData.depositRate
                ),
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                borrowedBuyingTick -
                actionData.depositTwo +
                accrualsExitOne -
                futureInterestOnExitAccruals,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance +
                accrualsFor(borrowedBuyingTick + accrualsExitOne, timeDeltaToEarlyRepay, rates[exitRateIndex]),
            account: lenderThree,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance -
                accrualsForUp(actionData.firstBorrow, loanDuration, actionData.depositRate) -
                accrualsForUp(actionData.secondBorrow, loanDuration - randomTimeDelta, actionData.depositRate) +
                accrualsForUp(
                    actionData.firstBorrow,
                    loanDuration - (timeDeltaToEarlyRepay + 3 * randomTimeDelta),
                    actionData.depositRate
                ) +
                accrualsForUp(
                    borrowedBuyingTick + accrualsExitOne,
                    loanDuration - (timeDeltaToEarlyRepay + 3 * randomTimeDelta),
                    rates[exitRateIndex]
                ),
            account: borrower,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }
}
