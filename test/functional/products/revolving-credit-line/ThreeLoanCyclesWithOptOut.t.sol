// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Two deposits in same ticks
//  - Full borrow
//  - One lender opts out
//  - Repay
//  - Full borrow
//  - OptedOut lender withdraws
//  - One lender opts out and withdraws only two loan cycles later
//  - Repay
//  - One lender deposits
//  - Borrow
//  - One lender deposits
//  - Borrow
//  - The new epoch lender opts out
//  - Repay
//  - Borrow
//  - The new epoch opted out lender withdraws

contract ThreeLoanCyclesWithOptOut is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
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
    ActionData actionData;
    VerificationData verificationData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);

        actionData = ActionData({
            rateOne: (19 * ONE) / 100,
            rateTwo: (20 * ONE) / 100,
            depositOne: 6e6 * ONE,
            depositTwo: 6e6 * ONE,
            depositThree: 6e6 * ONE,
            depositFour: 6e6 * ONE,
            firstBorrow: 12e6 * ONE
        });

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
            rate: actionData.rateOne,
            lender: lenderTwo,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        optOut({lender: lenderOne, rcl: rclAddress, positionId: 0});
        skip(10 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 13e6 * ONE});

        (, uint256 currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        uint256 availableFirstRepay = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });

        borrowFromRcl({amount: availableFirstRepay, borrower: borrower, rcl: rclAddress});

        optOut({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        skip(10 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 13e6 * ONE});

        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateOne,
            lender: lenderThree,
            rcl: rclAddress
        });

        (, currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        uint256 availableSecondRepay = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });

        borrowFromRcl({amount: availableSecondRepay, borrower: borrower, rcl: rclAddress});

        depositInTick({
            token: token,
            amount: actionData.depositFour,
            rate: actionData.rateOne,
            lender: lenderFour,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.depositFour, borrower: borrower, rcl: rclAddress});
        optOut({lender: lenderFour, rcl: rclAddress, positionId: 3});
        skip(10 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 19e6 * ONE});
        (, currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        uint256 availableThirdRepay = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });

        borrowFromRcl({amount: availableThirdRepay, borrower: borrower, rcl: rclAddress});
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});

        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderThree,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFour,
            account: lenderFour,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }

    function setExpectedEndBalances() internal {
        uint256 accrualsRateOneTenWeeks = accrualsFor(actionData.depositOne, 10 weeks, actionData.rateOne);
        verificationData.balanceCustodian = 0;
        verificationData.balanceLenderOne =
            startBalance +
            accrualsFor(actionData.depositOne, 10 weeks, actionData.rateOne);
        verificationData.balanceLenderTwo =
            startBalance +
            accrualsRateOneTenWeeks +
            accrualsFor(accrualsRateOneTenWeeks + actionData.depositOne, 10 weeks, actionData.rateOne);

        verificationData.balanceLenderThree = startBalance - actionData.depositFour;
        verificationData.balanceLenderFour = verificationData.balanceLenderOne;
    }
}
