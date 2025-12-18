// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Two deposits in two ticks
//  - 50% borrow
//  - 50% further borrow
//  - repay
//  - 50% borrow
//  - 50% further borrow
//  - repay
//  - 50% borrow
//  - 50% further borrow
//  - repay

contract ThreeLoanCyclesWithFurtherBorrows is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 depositFour;
        uint256 depositFive;
        uint256 depositSix;
        uint256 depositSeven;
        uint256 depositEight;
        uint256 firstBorrow;
        uint256 furtherBorrow;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOne;
        uint256 balanceLenderTwo;
        uint256 balanceLenderThree;
        uint256 balanceLenderFour;
        uint256 balanceLenderFive;
        uint256 balanceLenderSix;
        uint256 balanceLenderSeven;
        uint256 balanceLenderEight;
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
            depositOne: 2e6 * ONE,
            depositTwo: 2e6 * ONE,
            depositThree: 2e6 * ONE,
            depositFour: 2e6 * ONE,
            depositFive: 2e6 * ONE,
            depositSix: 2e6 * ONE,
            depositSeven: 2e6 * ONE,
            depositEight: 2e6 * ONE,
            firstBorrow: 4e6 * ONE,
            furtherBorrow: 4e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, lenderFive, startBalance);
        fundAccount(token, lenderSix, startBalance);
        fundAccount(token, lenderSeven, startBalance);
        fundAccount(token, lenderEight, startBalance);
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
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);

        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateOne,
            lender: lenderThree,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositFour,
            rate: actionData.rateTwo,
            lender: lenderFour,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.furtherBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 9e6 * ONE});

        (, uint256 currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        (, uint256 currentEpochIdTickTwo, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateTwo);
        uint256 availableTickOneFirstRepay = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });
        uint256 availableTickTwoFirstRepay = getTickEpochAvailable({
            rate: actionData.rateTwo,
            epochId: currentEpochIdTickTwo,
            rcl: rclAddress
        });

        borrowFromRcl({
            amount: availableTickOneFirstRepay + availableTickTwoFirstRepay,
            borrower: borrower,
            rcl: rclAddress
        });
        skip(5 weeks);

        depositInTick({
            token: token,
            amount: actionData.depositFive,
            rate: actionData.rateOne,
            lender: lenderFive,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositSix,
            rate: actionData.rateTwo,
            lender: lenderSix,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.furtherBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 13e6 * ONE});

        (, currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        (, currentEpochIdTickTwo, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateTwo);
        uint256 availableTickOne = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });
        uint256 availableTickTwo = getTickEpochAvailable({
            rate: actionData.rateTwo,
            epochId: currentEpochIdTickTwo,
            rcl: rclAddress
        });

        borrowFromRcl({amount: availableTickOne + availableTickTwo, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);

        depositInTick({
            token: token,
            amount: actionData.depositSeven,
            rate: actionData.rateOne,
            lender: lenderSeven,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositEight,
            rate: actionData.rateTwo,
            lender: lenderEight,
            rcl: rclAddress
        });
        borrowFromRcl({amount: actionData.furtherBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 18e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        withdraw({lender: lenderFive, rcl: rclAddress, positionId: 4});
        withdraw({lender: lenderSix, rcl: rclAddress, positionId: 5});
        withdraw({lender: lenderSeven, rcl: rclAddress, positionId: 6});
        withdraw({lender: lenderEight, rcl: rclAddress, positionId: 7});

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
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFive,
            account: lenderFive,
            token: token,
            errorMargin: 1e3
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderSix,
            account: lenderSix,
            token: token,
            errorMargin: 1e3
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderSeven,
            account: lenderSeven,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderEight,
            account: lenderEight,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 50);
    }

    function setExpectedEndBalances() internal {
        verificationData.balanceCustodian = 0;
        uint256 accrualsRateOneFiveWeeks = accrualsFor(actionData.depositOne, 5 weeks, actionData.rateOne);
        uint256 accrualsRateOneTenWeeks = accrualsFor(actionData.depositOne, 10 weeks, actionData.rateOne);
        uint256 accrualsRateTwoFiveWeeks = accrualsFor(actionData.depositOne, 5 weeks, actionData.rateTwo);
        uint256 accrualsRateTwoTenWeeks = accrualsFor(actionData.depositOne, 10 weeks, actionData.rateTwo);

        verificationData.balanceLenderEight = startBalance + accrualsRateTwoFiveWeeks;
        verificationData.balanceLenderSeven = startBalance + accrualsRateOneFiveWeeks;
        verificationData.balanceLenderSix =
            startBalance +
            accrualsRateTwoTenWeeks +
            accrualsRateTwoFiveWeeks +
            accrualsFor(accrualsRateTwoFiveWeeks, 10 weeks, actionData.rateTwo);
        verificationData.balanceLenderFive =
            startBalance +
            accrualsRateOneTenWeeks +
            accrualsRateOneFiveWeeks +
            accrualsFor(accrualsRateOneFiveWeeks, 10 weeks, actionData.rateOne);
        verificationData.balanceLenderFour =
            startBalance +
            accrualsRateTwoFiveWeeks +
            accrualsFor(accrualsRateTwoFiveWeeks + actionData.depositThree, 10 weeks, actionData.rateTwo) +
            accrualsFor(
                accrualsRateTwoFiveWeeks +
                    actionData.depositThree +
                    accrualsFor(accrualsRateTwoFiveWeeks + actionData.depositThree, 10 weeks, actionData.rateTwo),
                10 weeks,
                actionData.rateTwo
            );

        verificationData.balanceLenderThree =
            startBalance +
            accrualsRateOneFiveWeeks +
            accrualsFor(accrualsRateOneFiveWeeks + actionData.depositThree, 10 weeks, actionData.rateOne) +
            accrualsFor(
                accrualsRateOneFiveWeeks +
                    actionData.depositThree +
                    accrualsFor(accrualsRateOneFiveWeeks + actionData.depositThree, 10 weeks, actionData.rateOne),
                10 weeks,
                actionData.rateOne
            );

        verificationData.balanceLenderOne =
            startBalance +
            accrualsRateOneTenWeeks +
            accrualsFor(accrualsRateOneTenWeeks + actionData.depositThree, 10 weeks, actionData.rateOne) +
            accrualsFor(
                accrualsRateOneTenWeeks +
                    actionData.depositThree +
                    accrualsFor(accrualsRateOneTenWeeks + actionData.depositThree, 10 weeks, actionData.rateOne),
                10 weeks,
                actionData.rateOne
            );

        verificationData.balanceLenderTwo =
            startBalance +
            accrualsRateTwoTenWeeks +
            accrualsFor(accrualsRateTwoTenWeeks + actionData.depositThree, 10 weeks, actionData.rateTwo) +
            accrualsFor(
                accrualsRateTwoTenWeeks +
                    actionData.depositThree +
                    accrualsFor(accrualsRateTwoTenWeeks + actionData.depositThree, 10 weeks, actionData.rateTwo),
                10 weeks,
                actionData.rateTwo
            );
    }
}
