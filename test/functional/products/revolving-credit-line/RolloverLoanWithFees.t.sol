// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

// Scenario:
//  - Three ticks with one lender each
//  - Full borrow
//  - Rollover loan with extra borrow, reduction in debt and neither

contract RolloverLoanWithFees is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 depositOne;
        uint256 depositTwo;
        uint256 depositThree;
        uint256 firstBorrow;
    }

    uint256 startTime;
    uint256 startBalance;

    ActionData actionData;
    uint256 borrowingFeesRate;
    uint256 interestFeesRate;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: ONE / 10,
            rateTwo: (11 * ONE) / 100,
            rateThree: (12 * ONE) / 100,
            depositOne: 4e6 * ONE,
            depositTwo: 4e6 * ONE,
            depositThree: 10e6 * ONE,
            firstBorrow: 12e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        startTime = block.timestamp;
        borrowingFeesRate = ONE / 100;
        interestFeesRate = ONE / 10;
        bytes memory feesControllerConfig = abi.encode(0, 0, 0, 0, 0, borrowingFeesRate, interestFeesRate);
        rclAddress = createPool('', feesControllerConfig, 'BorrowerA+RCL2');
        vm.prank(governance, governance);
        RevolvingCreditLine(rclAddress).toggleRolloverEnabled();
    }

    function test(uint256 secondLoanBorrowAmount) external {
        uint256 interestFees = (accrualsForUp(actionData.depositOne, loanDuration, actionData.rateOne) +
            accrualsForUp(actionData.depositTwo, loanDuration, actionData.rateTwo) +
            accrualsForUp(
                actionData.firstBorrow - actionData.depositOne - actionData.depositTwo,
                loanDuration,
                actionData.rateThree
            )).mulUp(interestFeesRate);
        uint256 notBorrowed = actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow;

        uint256 toBeRepaidFirstLoan = accrualsForUp(actionData.depositOne, loanDuration, actionData.rateOne) +
            accrualsForUp(actionData.depositTwo, loanDuration, actionData.rateTwo) +
            accrualsForUp(
                actionData.firstBorrow - actionData.depositOne - actionData.depositTwo,
                loanDuration,
                actionData.rateThree
            ) +
            actionData.firstBorrow;

        uint256 availableAfterFirstLoan = toBeRepaidFirstLoan - interestFees + notBorrowed;

        secondLoanBorrowAmount = bound(
            secondLoanBorrowAmount,
            minDepositAmount,
            availableAfterFirstLoan - minDepositAmount
        );
        // Deposit in three new ticks
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositTwo,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.depositThree,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        // Provide permissions
        allowBorrowerAndRepayerForPool({
            governance: governance,
            borrower: borrower,
            rcl: rclAddress,
            poolId: 'BorrowerA+RCL2'
        });

        // Borrower borrows part of the liqudiity
        borrowFromRcl({amount: actionData.firstBorrow, borrower: borrower, rcl: rclAddress});

        skip(loanDuration);

        uint256 borrowFeesFirstLoan = actionData.firstBorrow.mulUp(borrowingFeesRate);
        uint256 borrowFeesSecondLoan = secondLoanBorrowAmount.mulUp(borrowingFeesRate);

        assertErc20Balance({
            expectedBalance: startBalance + actionData.firstBorrow - borrowFeesFirstLoan,
            account: borrower,
            token: token,
            errorMargin: 10
        });

        uint256 custodianBalance;

        custodianBalance =
            actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow;

        assertErc20Balance({expectedBalance: custodianBalance, account: custodian, token: token, errorMargin: 10});

        uint256 toBePaidByBorrower = (toBeRepaidFirstLoan > (secondLoanBorrowAmount - borrowFeesSecondLoan))
            ? toBeRepaidFirstLoan - (secondLoanBorrowAmount - borrowFeesSecondLoan)
            : 0;

        rollover({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            newBorrowAmount: secondLoanBorrowAmount,
            toBePaidByBorrower: toBePaidByBorrower
        });

        custodianBalance =
            actionData.depositOne +
            actionData.depositTwo +
            actionData.depositThree -
            actionData.firstBorrow -
            interestFees;

        if (toBePaidByBorrower > 0) {
            custodianBalance += toBePaidByBorrower;
            custodianBalance -= borrowFeesSecondLoan;
        } else {
            custodianBalance -= secondLoanBorrowAmount - borrowFeesSecondLoan - toBeRepaidFirstLoan;
            custodianBalance -= borrowFeesSecondLoan;
        }
        uint256 balanceBorrower = startBalance + actionData.firstBorrow - borrowFeesFirstLoan;

        if (toBePaidByBorrower > 0) {
            balanceBorrower -= toBePaidByBorrower;
        } else {
            balanceBorrower += secondLoanBorrowAmount - borrowFeesSecondLoan - toBeRepaidFirstLoan;
        }

        assertErc20Balance({expectedBalance: balanceBorrower, account: borrower, token: token, errorMargin: 10});
        assertErc20Balance({expectedBalance: custodianBalance, account: custodian, token: token, errorMargin: 10});

        assertErc20Balance({
            expectedBalance: borrowFeesFirstLoan + borrowFeesSecondLoan + interestFees,
            account: rclAddress,
            token: token,
            errorMargin: 10
        });

        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositOne,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositTwo,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: startBalance - actionData.depositThree,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });
    }
}
