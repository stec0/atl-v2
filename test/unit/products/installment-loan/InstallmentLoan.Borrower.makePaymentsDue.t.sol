// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTypes.sol';

contract InstallmentLoanBorrowersMakePymentsDueTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    uint256 installmentPayment;
    uint256 earnings;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanBorrowersRepayTest contract');
        instanceAddress = address(installmentLoanA);
    }

    function testMakePaymentsDueOnlyBorrowerRevert() public {
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(minDepositAmount, borrower);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        installmentLoanA.makePaymentsDue();
    }

    function testMakePaymentsDueNoInstallementDueRevert(uint256 timeSkipped) public {
        timeSkipped = bound(timeSkipped, 0, paymentPeriod - 1);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(minDepositAmount, borrower);

        skip(timeSkipped);
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_PAYMENTS_DUE.selector);
        installmentLoanA.makePaymentsDue();
    }

    function testMakePaymentsDueSeveralPaymentsFinalPaymentReverts(uint256 depositOne, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(borrowAmount, borrower);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        skip((totalPaymentCount - 1) * paymentPeriod);

        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount - 1, installmentPayment * (totalPaymentCount - 1), 0);
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        skip(paymentPeriod);

        vm.expectRevert(LoanErrors.LOAN_NO_FINAL_PAYMENT.selector);
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount - (borrowAmount * (totalPaymentCount - 1)).div(totalPaymentCount * ONE),
            expectedAccruals: earnings
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne - borrowAmount + installmentPayment * totalPaymentCount,
            expectedRepartitionBorrowedAmount: borrowAmount - (totalPaymentCount - 1) * (installmentPayment - earnings),
            expectedRepartitionWithdrawable: depositOne - borrowAmount + installmentPayment * (totalPaymentCount - 1),
            positionExists: true
        });
    }

    function testMakePaymentsDueSomeInstallmentsPaidWithFees(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 installmentsToPay
    ) public {
        installmentsToPay = bound(installmentsToPay, 1, poolBConfigs.loanDuration / paymentPeriod - 1);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(installmentLoanB), _5p);

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );

        skip(installmentsToPay * paymentPeriod);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            installmentsToPay,
            installmentPayment * installmentsToPay,
            (installmentsToPay * earnings).mul(_5p)
        );
        vm.prank(borrower, borrower);
        installmentLoanB.makePaymentsDue();
        instanceAddress = address(installmentLoanB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount - (borrowAmount * installmentsToPay).div(totalPaymentCount * ONE),
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount +
                installmentPayment *
                installmentsToPay -
                installmentsToPay *
                (installmentPayment - earnings),
            expectedRepartitionBorrowedAmount: borrowAmount - installmentsToPay * (installmentPayment - earnings),
            expectedRepartitionWithdrawable: depositAmount - borrowAmount + installmentPayment * installmentsToPay,
            positionExists: true
        });
    }
}
