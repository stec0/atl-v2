// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Three deposits in three ticks
//  - Full Borrow
//  - Three deposits in three ticks
//  - Full borrow
//  - Repay
//  - Three deposits in three ticks
//  - Full borrow
//  - Repay
//  - Full borrow
//  - Three deposits in three ticks
//  - Repay

contract ThreeLoanCyclesWithMultipleTicksAndEpochs is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 standardDeposit;
        uint256 standardBorrow;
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
            rateOne: (14 * ONE) / 100,
            rateTwo: (17 * ONE) / 100,
            rateThree: (20 * ONE) / 100,
            standardDeposit: 3e6 * ONE,
            standardBorrow: 9e6 * ONE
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
            amount: actionData.standardDeposit,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(3 hours);

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.standardBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateOne,
            lender: lenderFour,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderFive,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateThree,
            lender: lenderSix,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.standardBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 20e6 * ONE});

        (, uint256 currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        (, uint256 currentEpochIdTickTwo, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateTwo);
        (, uint256 currentEpochIdTickThree, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateThree);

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
        uint256 availableTickThreeFirstRepay = getTickEpochAvailable({
            rate: actionData.rateThree,
            epochId: currentEpochIdTickThree,
            rcl: rclAddress
        });

        borrowFromRcl({
            amount: availableTickOneFirstRepay + availableTickTwoFirstRepay + availableTickThreeFirstRepay,
            borrower: borrower,
            rcl: rclAddress
        });

        skip(10 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 20e6 * ONE});

        (, currentEpochIdTickOne, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateOne);
        (, currentEpochIdTickTwo, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateTwo);
        (, currentEpochIdTickThree, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateThree);
        uint256 availableTickOneSecondRepay = getTickEpochAvailable({
            rate: actionData.rateOne,
            epochId: currentEpochIdTickOne,
            rcl: rclAddress
        });
        uint256 availableTickTwoSecondRepay = getTickEpochAvailable({
            rate: actionData.rateTwo,
            epochId: currentEpochIdTickTwo,
            rcl: rclAddress
        });
        uint256 availableTickThreeSecondRepay = getTickEpochAvailable({
            rate: actionData.rateThree,
            epochId: currentEpochIdTickThree,
            rcl: rclAddress
        });

        borrowFromRcl({
            amount: availableTickOneSecondRepay + availableTickTwoSecondRepay + availableTickThreeSecondRepay,
            borrower: borrower,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateOne,
            lender: lenderSeven,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderEight,
            rcl: rclAddress
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateThree,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(5 weeks);

        borrowFromRcl({amount: actionData.standardBorrow, borrower: borrower, rcl: rclAddress});
        skip(5 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 30e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        withdraw({lender: lenderFive, rcl: rclAddress, positionId: 4});
        withdraw({lender: lenderSix, rcl: rclAddress, positionId: 5});
        withdraw({lender: lenderSeven, rcl: rclAddress, positionId: 6});
        withdraw({lender: lenderEight, rcl: rclAddress, positionId: 7});
        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 8});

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
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderSix,
            account: lenderSix,
            token: token,
            errorMargin: 10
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
        uint256 accrualsRateOneFiveWeeks = accrualsFor(actionData.standardDeposit, 5 weeks, actionData.rateOne);

        uint256 accrualsRateOneTenWeeks = accrualsFor(actionData.standardDeposit, 10 weeks, actionData.rateOne);
        uint256 accrualsRateTwoFiveWeeks = accrualsFor(actionData.standardDeposit, 5 weeks, actionData.rateTwo);
        uint256 accrualsRateTwoTenWeeks = accrualsFor(actionData.standardDeposit, 10 weeks, actionData.rateTwo);

        uint256 accrualsRateThreeFiveWeeks = accrualsFor(actionData.standardDeposit, 5 weeks, actionData.rateThree);
        uint256 accrualsRateThreeTenWeeks = accrualsFor(actionData.standardDeposit, 10 weeks, actionData.rateThree);
        verificationData.balanceLenderEight = startBalance + accrualsRateTwoFiveWeeks;
        verificationData.balanceLenderSeven = startBalance + accrualsRateOneFiveWeeks;
        verificationData.balanceLenderSix =
            startBalance +
            accrualsRateThreeFiveWeeks +
            accrualsFor(accrualsRateThreeFiveWeeks + actionData.standardDeposit, 10 weeks, actionData.rateThree) +
            accrualsFor(
                accrualsRateThreeFiveWeeks +
                    accrualsFor(
                        accrualsRateThreeFiveWeeks + actionData.standardDeposit,
                        10 weeks,
                        actionData.rateThree
                    ) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateThree
            );

        verificationData.balanceLenderFive =
            startBalance +
            accrualsRateTwoFiveWeeks +
            accrualsFor(accrualsRateTwoFiveWeeks + actionData.standardDeposit, 10 weeks, actionData.rateTwo) +
            accrualsFor(
                accrualsRateTwoFiveWeeks +
                    accrualsFor(accrualsRateTwoFiveWeeks + actionData.standardDeposit, 10 weeks, actionData.rateTwo) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateTwo
            );
        verificationData.balanceLenderFour =
            startBalance +
            accrualsRateOneFiveWeeks +
            accrualsFor(accrualsRateOneFiveWeeks + actionData.standardDeposit, 10 weeks, actionData.rateOne) +
            accrualsFor(
                accrualsRateOneFiveWeeks +
                    accrualsFor(accrualsRateOneFiveWeeks + actionData.standardDeposit, 10 weeks, actionData.rateOne) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateOne
            );

        verificationData.balanceLenderThree =
            startBalance +
            accrualsRateThreeTenWeeks +
            accrualsFor(accrualsRateThreeTenWeeks + actionData.standardDeposit, 10 weeks, actionData.rateThree) +
            accrualsFor(
                accrualsRateThreeTenWeeks +
                    accrualsFor(
                        accrualsRateThreeTenWeeks + actionData.standardDeposit,
                        10 weeks,
                        actionData.rateThree
                    ) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateThree
            );

        verificationData.balanceLenderTwo =
            startBalance +
            accrualsRateTwoTenWeeks +
            accrualsFor(accrualsRateTwoTenWeeks + actionData.standardDeposit, 10 weeks, actionData.rateTwo) +
            accrualsFor(
                accrualsRateTwoTenWeeks +
                    accrualsFor(accrualsRateTwoTenWeeks + actionData.standardDeposit, 10 weeks, actionData.rateTwo) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateTwo
            );

        verificationData.balanceLenderOne =
            startBalance +
            accrualsRateOneTenWeeks +
            accrualsRateThreeFiveWeeks +
            accrualsFor(accrualsRateOneTenWeeks + actionData.standardDeposit, 10 weeks, actionData.rateOne) +
            accrualsFor(
                accrualsRateOneTenWeeks +
                    accrualsFor(accrualsRateOneTenWeeks + actionData.standardDeposit, 10 weeks, actionData.rateOne) +
                    actionData.standardDeposit,
                10 weeks,
                actionData.rateOne
            );
    }
}
