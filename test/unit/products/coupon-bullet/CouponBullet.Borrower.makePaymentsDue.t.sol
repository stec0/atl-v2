// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTypes.sol';

contract CouponBulletBorrowersMakePymentsDueTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletBorrowersRepayTest contract');
        instanceAddress = address(couponBulletA);
    }

    function testMakePaymentsDueOnlyBorrowerRevert() public {
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(minDepositAmount, borrower);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        couponBulletA.makePaymentsDue();
    }

    function testMakePaymentsDueNoCouponDueRevert(uint256 timeDelta) public {
        timeDelta = bound(timeDelta, 0, paymentPeriod - 1);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(minDepositAmount, borrower);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_PAYMENTS_DUE.selector);
        couponBulletA.makePaymentsDue();
    }

    function testMakePaymentsDueSeveralPaymentsFinalPaymentReverts(uint256 depositOne, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        skip((totalPaymentCount - 1) * paymentPeriod);

        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount - 1, expectedPaymentAmount * (totalPaymentCount - 1), 0);
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        skip(paymentPeriod);

        vm.expectRevert(LoanErrors.LOAN_NO_FINAL_PAYMENT.selector);
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: expectedPaymentAmount
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne + expectedPaymentAmount * totalPaymentCount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositOne -
                borrowAmount +
                expectedPaymentAmount *
                (totalPaymentCount - 1),
            positionExists: true
        });
    }

    function testMakePaymentsDueSomeCouponsPaidWithFees(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 couponsToPay
    ) public {
        couponsToPay = bound(couponsToPay, 1, poolBConfigs.loanDuration / paymentPeriod - 1);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(couponBulletB), _5p);

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletB.deposit(_5p, depositOne, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);

        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        {
            uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
            skip(couponsToPay * paymentPeriod);
            vm.expectEmit(true, true, false, true);
            emit PaymentMade(
                borrower,
                couponsToPay,
                expectedPaymentAmount * couponsToPay,
                (couponsToPay * expectedPaymentAmount).mul(_5p)
            );
            vm.prank(borrower, borrower);
            couponBulletB.makePaymentsDue();
            instanceAddress = address(couponBulletB);
            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
                expectedDeposits: depositOne,
                expectedTotalPaymentsCount: totalPaymentCount,
                expectedTotalBorrowed: borrowAmount,
                expectedAccruals: 0
            });
        }
        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne + expectedPaymentAmount * couponsToPay,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositOne - borrowAmount + expectedPaymentAmount * couponsToPay,
            positionExists: true
        });
    }
}
