// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract BulletLenderUpdateRateTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletLenderUpdateRateTest contract');
    }

    function testUpdateRateRevertsInOrigintionPhase() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletA.updateRate(0, _6p);

        vm.prank(governance, governance);
        bulletA.enableOriginationPhase();
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        vm.prank(lenderOne);
        bulletA.updateRate(0, _6p);
    }

    function testUpdateRateRevertsInIssuedPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(ONE, borrower);

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletA.updateRate(positionOne, _6p);
    }

    function testDepositRevertsInNonStandardRepaymentPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(ONE, borrower);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(bulletA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        bulletA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        bulletA.executeTimelock();
        vm.stopPrank();

        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletA.updateRate(positionOne, _6p);
    }

    function testUpdateRateOnlyAllowedByOwner() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        bulletA.updateRate(0, _6p);
    }

    function testUpdateRateWithRateTooLowNotAllowed(uint256 rate) public {
        rate = bound(rate, 0, _5p - 1);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MIN_RATE.selector);
        bulletA.updateRate(positionId, rate);
    }

    function testUpdateRateWithRateTooHighNotAllowed(uint256 rate) public {
        rate = bound(rate, _15p + 1, HUNDRED_BILLION);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MAX_RATE.selector);
        bulletA.updateRate(positionId, rate);
    }

    function testUpdateRateWithInvalidRateNotAllowed(uint256 rate) public {
        rate = bound(rate, _5p + 1, _6p - 1);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_INVALID_RATE_SPACING.selector);
        bulletA.updateRate(positionId, rate);
    }

    function testUpdateRateSuccessfully(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(bulletA);

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        bulletA.updateRate(positionId, _6p);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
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
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(bulletA);

        vm.startPrank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        bulletA.updateRate(positionId, _6p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _6p, _15p);
        bulletA.updateRate(positionId, _15p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _15p, _10p);
        bulletA.updateRate(positionId, _10p);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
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
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        bulletA.deposit(_6p, depositAmount, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        bulletA.updateRate(positionId, _6p);

        instanceAddress = address(bulletA);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: 3 * depositAmount,
            expectedTotalPaymentsCount: 0,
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
