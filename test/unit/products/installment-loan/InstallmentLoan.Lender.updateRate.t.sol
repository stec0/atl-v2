// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract InstallmentLoanLenderUpdateRateTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanLenderUpdateRateTest contract');
    }

    function testUpdateRateRevertsInOrigintionPhase() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        installmentLoanA.updateRate(0, _6p);

        vm.prank(governance, governance);
        installmentLoanA.enableOriginationPhase();
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        vm.prank(lenderOne);
        installmentLoanA.updateRate(0, _6p);
    }

    function testUpdateRateRevertsInIssuedPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(ONE, borrower);

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        installmentLoanA.updateRate(positionOne, _6p);
    }

    function testUpdateRateRevertsInNonStandardRepaymentPhase() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, ONE, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(ONE, borrower);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(installmentLoanA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        installmentLoanA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        installmentLoanA.executeTimelock();
        vm.stopPrank();

        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE.selector);
        installmentLoanA.updateRate(positionOne, _6p);
    }

    function testUpdateRateOnlyAllowedByOwner() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, 10 ether, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        installmentLoanA.updateRate(0, _6p);
    }

    function testUpdateRateWithRateTooLowNotAllowed() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, 10 ether, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MIN_RATE.selector);
        installmentLoanA.updateRate(0, 0.04 ether);
    }

    function testUpdateRateWithRateTooHighNotAllowed() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, 10 ether, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_OUT_OF_BOUND_MAX_RATE.selector);
        installmentLoanA.updateRate(0, 0.16 ether);
    }

    function testUpdateRateWithInvalidRateNotAllowed() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, 10 ether, lenderOne);
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_INVALID_RATE_SPACING.selector);
        installmentLoanA.updateRate(0, 0.051 ether);
    }

    function testUpdateRateSuccessfully(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(installmentLoanA);

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        installmentLoanA.updateRate(positionId, _6p);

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
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(installmentLoanA);

        vm.startPrank(lenderOne);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        installmentLoanA.updateRate(positionId, _6p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _6p, _15p);
        installmentLoanA.updateRate(positionId, _15p);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _15p, _10p);
        installmentLoanA.updateRate(positionId, _10p);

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
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_6p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        instanceAddress = address(installmentLoanA);
        vm.expectEmit(true, true, false, true);
        emit RateUpdated(0, lenderOne, _5p, _6p);
        installmentLoanA.updateRate(positionId, _6p);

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
