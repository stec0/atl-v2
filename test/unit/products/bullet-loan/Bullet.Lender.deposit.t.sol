// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract BulletLenderDepositTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletLenderDepositTest contract');
    }

    function testDepositPreEscrow() public {
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletB.deposit(_5p, ONE, lenderOne);
    }

    function testDepositPostBookBuildingPhase() public {
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletB.deposit(_5p, ONE, lenderOne);
    }

    function testDepositUnauthorizedLender() public {
        vm.prank(governance);
        rolesManagerA.toggleRestrictionsForPool(instanceIdA);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ONLY_LENDER.selector);
        bulletA.deposit(_5p, ONE, lenderOne);
    }

    function testDepositRevertsInOriginationPhasee() public {
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletA.deposit(_5p, ONE, lenderOne);

        vm.prank(governance, governance);
        bulletA.enableOriginationPhase();
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        vm.prank(lenderOne);
        bulletA.deposit(_5p, ONE, lenderOne);
    }

    function testDepositRevertsInIssuedPhase() public {
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, ONE, lenderOne);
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

        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        bulletA.deposit(_5p, ONE, lenderOne);
    }

    function testDepositRevertsInNonStandardRepaymentPhase() public {
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, ONE, lenderOne);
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
        bulletA.deposit(_5p, ONE, lenderOne);
    }

    function testDepositTooLowNotAllowed(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, 0, minDepositAmount - 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_DEPOSIT_AMOUNT_TOO_LOW.selector);
        bulletA.deposit(_5p, depositAmount, lenderOne);
    }

    function testDepositRateTooLowNotAllowed(uint256 rate) public {
        rate = bound(rate, 0, _5p - 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MIN_RATE.selector);
        bulletA.deposit(rate, minDepositAmount, lenderOne);
    }

    function testDepositRateTooHighNotAllowed(uint256 rate) public {
        rate = bound(rate, _15p + 1, HUNDRED_BILLION);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MAX_RATE.selector);
        bulletA.deposit(rate, minDepositAmount, lenderOne);
    }

    function testDepositInvalidRateNotAllowed(uint256 rate) public {
        rate = bound(rate, _5p + 1, _6p - 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_INVALID_RATE_SPACING.selector);
        bulletA.deposit(rate, minDepositAmount, lenderOne);
    }

    function testSuccessfulDeposit(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.prank(lenderOne);
        vm.expectEmit(true, true, true, false);
        emit Transfer(address(0), lenderOne, 0);
        vm.expectEmit(true, true, false, true);
        emit Deposited(0, lenderOne, _5p, depositAmount);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(bulletA);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount,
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

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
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
