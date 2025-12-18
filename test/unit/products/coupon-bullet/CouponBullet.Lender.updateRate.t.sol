// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract CouponBulletLenderUpdateRateTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletLenderUpdateRateTest contract');
    }

    function testUpdateRateRevertsInOrigintionPhase() public {
        vm.prank(lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        couponBulletA.updateRate(0, _6p);

        vm.prank(governance, governance);
        couponBulletA.enableOriginationPhase();
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        vm.prank(lenderOne);
        couponBulletA.updateRate(0, _6p);
    }

    function testUpdateRateRevertsInIssuedPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(ONE, borrower);

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        couponBulletA.updateRate(positionOne, _6p);
    }

    function testUpdateRateRevertsInNonStandardRepaymentPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(ONE, borrower);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(couponBulletA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        couponBulletA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        couponBulletA.executeTimelock();
        vm.stopPrank();

        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        couponBulletA.updateRate(positionOne, _6p);
    }

    function testUpdateRateOnlyAllowedByOwner() public {
        vm.prank(lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        couponBulletA.updateRate(0, _6p);
    }

    function testUpdateRateWithRateTooLowNotAllowed(uint256 rate) public {
        rate = bound(rate, 0, minRate - 1);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MIN_RATE.selector);
        couponBulletA.updateRate(positionId, rate);
    }

    function testUpdateRateWithRateTooHighNotAllowed(uint256 rate) public {
        rate = bound(rate, maxRate + 1, type(uint256).max);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MAX_RATE.selector);
        couponBulletA.updateRate(positionId, rate);
    }

    function testUpdateRateWithInvalidRateNotAllowed() public {
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_INVALID_RATE_SPACING.selector);
        couponBulletA.updateRate(positionId, 0.051 ether);
    }

    function testUpdateRateSuccessfully(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(couponBulletA);

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        couponBulletA.updateRate(positionId, _6p);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: 0,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _6p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _6p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount,
            positionExists: true
        });
    }

    function testUpdateRateSuccessfullyManyTimes(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(couponBulletA);

        vm.startPrank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        couponBulletA.updateRate(positionId, _6p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _6p, _15p);
        couponBulletA.updateRate(positionId, _15p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _15p, _10p);
        couponBulletA.updateRate(positionId, _10p);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: 0,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _6p,
            expectedDepositedAmount: 0,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _15p,
            expectedDepositedAmount: 0,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _10p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _10p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount,
            positionExists: true
        });
    }

    function testUpdateRateNoneEmptyToNoneEmptyTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION / 3);

        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        couponBulletA.deposit(_6p, depositAmount, lenderOne);
        couponBulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(couponBulletA);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        couponBulletA.updateRate(positionId, _6p);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: 3 * depositAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _6p,
            expectedDepositedAmount: 2 * depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _6p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount,
            positionExists: true
        });
    }
}
