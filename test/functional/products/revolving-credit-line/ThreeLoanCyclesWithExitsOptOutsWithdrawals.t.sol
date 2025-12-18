// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Two ticks with one lender each (lender one and lender two)
//  - Borrow full first tick
//  - During borrow lender one exits into lender two
//  - Lender two opts out
//  - Lender three deposits
//  - Borrower Repays
//  - Borrower partially tick two
//  - Lender four deposits in tick
//  - Lender three exits
//  - Borrower Repays
//  - Lender four withdraws
//  - Lender five deposits
//  - Full borrow
//  - Full repay

contract ThreeLoanCyclesWithExitsOptOutsWithdrawals is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 standardDeposit;
        uint256 depositLenderTwo;
        uint256 firstBorrow;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOneAfterExit;
        uint256 balanceLenderOneFinal;
        uint256 balanceLenderTwo;
        uint256 balanceLenderThree;
        uint256 balanceLenderFour;
        uint256 balanceLenderFive;
        uint256 balanceBorrower;
    }

    uint256 startTime;
    uint256 startBalance;
    uint256 expectedAvailableTickThree;
    uint256 expectedAvailableTickFour;
    uint256 swappedAccrualsInterests;
    uint256 tickCurrentToBorrowEquivalent;
    uint256 tickCurrentToBorrowEquivalentExitOne;
    uint256 accrualsExitOne;
    uint256 swappedAccrualsInterestsExitOne;
    uint256 tickCurrentToBorrowEquivalentExitTwo;
    uint256 accrualsExitTwo;
    uint256 swappedAccrualsInterestsExitTwo;
    ActionData actionData;
    VerificationData verificationData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: ONE / 10,
            rateTwo: (11 * ONE) / 100,
            standardDeposit: 10e6 * ONE,
            depositLenderTwo: 15e6 * ONE,
            firstBorrow: 10e6 * ONE
        });
        computeExpectedState();

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, lenderFive, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
        setExpectedEndBalances();

        startTime = block.timestamp;
    }

    function test() external {
        // Deposit into two ticks
        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(2 hours);

        depositInTick({
            token: token,
            amount: actionData.depositLenderTwo,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});

        skip(5 weeks);

        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOneAfterExit,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        optOut({lender: lenderTwo, rcl: rclAddress, positionId: 1});

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderThree,
            rcl: rclAddress
        });

        skip(5 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        (, uint256 currentEpochIdTickTwo, , , , , , ) = RevolvingCreditLine(rclAddress).ticks(actionData.rateTwo);
        uint256 availableTickTwoFirstRepay = getTickEpochAvailable({
            rate: actionData.rateTwo,
            epochId: currentEpochIdTickTwo,
            rcl: rclAddress
        });
        borrowFromRcl({amount: availableTickTwoFirstRepay / 2, borrower: borrower, rcl: rclAddress});

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderOne,
            rcl: rclAddress
        });

        skip(1 weeks);

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 3});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderOneFinal,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        depositInTick({
            token: token,
            amount: actionData.depositLenderTwo,
            rate: actionData.rateTwo,
            lender: lenderFour,
            rcl: rclAddress
        });

        skip(4 weeks);

        exit({lender: lenderThree, rcl: rclAddress, positionId: 2});

        skip(5 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 10e6 * ONE});

        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 4});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFour,
            account: lenderFour,
            token: token,
            errorMargin: 10
        });

        depositInTick({
            token: token,
            amount: actionData.standardDeposit,
            rate: actionData.rateTwo,
            lender: lenderFive,
            rcl: rclAddress
        });

        uint256 availableTickTwoSecondRepay = getTickEpochAvailable({
            rate: actionData.rateTwo,
            epochId: currentEpochIdTickTwo,
            rcl: rclAddress
        });
        borrowFromRcl({amount: availableTickTwoSecondRepay, borrower: borrower, rcl: rclAddress});

        skip(10 weeks);

        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});

        withdraw({lender: lenderFive, rcl: rclAddress, positionId: 5});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderFive,
            account: lenderFive,
            token: token,
            errorMargin: 10
        });

        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: verificationData.balanceLenderTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }

    function setExpectedEndBalances() internal {
        verificationData.balanceCustodian = 0;
        verificationData.balanceLenderOneAfterExit =
            startBalance -
            actionData.standardDeposit +
            tickCurrentToBorrowEquivalentExitOne +
            accrualsExitOne -
            swappedAccrualsInterestsExitOne;

        verificationData.balanceLenderOneFinal = verificationData.balanceLenderOneAfterExit;

        verificationData.balanceLenderTwo =
            startBalance -
            actionData.depositLenderTwo +
            accrualsFor(tickCurrentToBorrowEquivalentExitOne + accrualsExitOne, 5 weeks, actionData.rateTwo) +
            (tickCurrentToBorrowEquivalentExitOne + accrualsExitOne) +
            (actionData.depositLenderTwo - tickCurrentToBorrowEquivalentExitOne - accrualsExitOne);

        verificationData.balanceLenderThree =
            startBalance -
            actionData.standardDeposit +
            tickCurrentToBorrowEquivalentExitTwo +
            accrualsExitTwo -
            swappedAccrualsInterestsExitTwo +
            actionData.standardDeposit /
            2;

        verificationData.balanceLenderFour =
            startBalance -
            actionData.depositLenderTwo +
            accrualsFor(tickCurrentToBorrowEquivalentExitTwo + accrualsExitTwo, 5 weeks, actionData.rateTwo) +
            (tickCurrentToBorrowEquivalentExitTwo + accrualsExitTwo) +
            (actionData.depositLenderTwo - tickCurrentToBorrowEquivalentExitTwo - accrualsExitTwo);

        verificationData.balanceLenderFive =
            startBalance +
            accrualsFor(actionData.standardDeposit, 10 weeks, actionData.rateTwo);
    }

    function computeExpectedState() internal {
        uint256 currentValueToEndOfLoanMultiplierExitOne = RAY + accrualsFor(RAY, 5 weeks, actionData.rateTwo);
        uint256 endOfLoanBorrowEquivalentExitOne = accrualsFor(
            actionData.standardDeposit,
            5 weeks,
            actionData.rateOne
        ) + actionData.standardDeposit;
        tickCurrentToBorrowEquivalentExitOne = endOfLoanBorrowEquivalentExitOne.div(
            currentValueToEndOfLoanMultiplierExitOne,
            RAY
        );
        accrualsExitOne = accrualsFor(actionData.standardDeposit, 5 weeks, actionData.rateOne);

        swappedAccrualsInterestsExitOne = accrualsFor(accrualsExitOne, 5 weeks, actionData.rateTwo);

        tickCurrentToBorrowEquivalentExitTwo = actionData.standardDeposit / 2;
        accrualsExitTwo = accrualsFor(actionData.standardDeposit / 2, 5 weeks, actionData.rateTwo);

        swappedAccrualsInterestsExitTwo = accrualsFor(accrualsExitTwo, 5 weeks, actionData.rateTwo);
    }
}
