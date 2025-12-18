// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract InstallmentLoanLenderWithdrawTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    uint256 installmentPayment;
    uint256 earnings;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanLenderWithdrawTest contract');
        instanceAddress = address(installmentLoanA);
    }

    function testWithdrawOfNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        installmentLoanA.withdraw(positionId);
    }

    function testWithdrawOfNotExistingPosition(uint256 positionId) public {
        positionId = bound(positionId, 1, type(uint256).max);
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert('NOT_MINTED');
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);
    }

    function testWithdrawTimelocked() public {
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        (, , uint256 depositBlockNumber, , ) = installmentLoanA.positions(positionId);
        vm.roll(depositBlockNumber);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        installmentLoanA.withdraw(positionId);
    }

    function testWithdrawOriginationPhaseNotAllowed() public {
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        installmentLoanA.enableOriginationPhase();
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.roll(block.number + 1);
        installmentLoanA.withdraw(positionId);
    }

    function testWithdrawBookBuildingPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, true, false);
        emit Transfer(lenderOne, address(0), 0);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(positionId, lenderOne, depositAmount);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: 0,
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

        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawPartiallyFilledTickIssuedPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, (targetOriginationAmount + 5 * ONE) / 3, HUNDRED_BILLION / 3);
        vm.startPrank(lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        vm.stopPrank();
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

        uint256 expectedWithdrawnPositionOne = depositAmount.mul(3 * depositAmount - targetOriginationAmount).div(
            3 * depositAmount
        );

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount / 3,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount / 3,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnPositionOne);
        installmentLoanA.withdraw(positionId);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            targetOriginationAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: 3 * depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: 3 * depositAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });
        positionId = 0;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: targetOriginationAmount / 3,
            expectedRepartitionBorrowedAmount: targetOriginationAmount / 3,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawPartiallyFilledTickDoubleWithdrawAttempt(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        installmentLoanA.withdraw(positionId);

        // Second withdraw should fail
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);
    }

    function testWithdrawPartiallyFilledTickIssuedPhaseWithOneInstallmentPaid(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount,
            positionExists: true
        });

        skip(paymentPeriod);
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            targetOriginationAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + earnings,
            expectedRepartitionBorrowedAmount: targetOriginationAmount - (installmentPayment - earnings),
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount + installmentPayment,
            positionExists: true
        });
        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount - targetOriginationAmount).div(
            depositAmount
        ) + depositAmount.mul(installmentPayment).div(depositAmount);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount - (installmentPayment - earnings),
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 1,
            expectedCurrentValue: targetOriginationAmount - (installmentPayment - earnings),
            expectedRepartitionBorrowedAmount: targetOriginationAmount - (installmentPayment - earnings),
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawPartiallyFilledTickIssuedPhaseWithOneInstallmentPaidSeveralPositionsInTick(
        uint256 depositAmount
    ) public {
        depositAmount = bound(depositAmount, (targetOriginationAmount + 5 * ONE) / 3, HUNDRED_BILLION / 3);
        vm.startPrank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        vm.stopPrank();
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount / 3,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount / 3,
            positionExists: true
        });

        skip(paymentPeriod);
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            targetOriginationAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + earnings / 3,
            expectedRepartitionBorrowedAmount: targetOriginationAmount / 3 - (installmentPayment - earnings) / 3,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount / 3 + installmentPayment / 3,
            positionExists: true
        });
        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(3 * depositAmount - targetOriginationAmount).div(
            3 * depositAmount
        ) + depositAmount.mul(installmentPayment).div(3 * depositAmount);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount * 3,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount - (installmentPayment - earnings),
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount * 3,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 1,
            expectedCurrentValue: depositAmount -
                (installmentPayment - earnings) /
                3 -
                (depositAmount - targetOriginationAmount / 3),
            expectedRepartitionBorrowedAmount: targetOriginationAmount / 3 - (installmentPayment - earnings) / 3,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawUnfilledTickIssuedPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, targetOriginationAmount, lenderOne);

        vm.prank(lenderTwo);
        positionId = installmentLoanA.deposit(_6p, depositAmount, lenderTwo);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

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

        vm.prank(lenderTwo);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(1, lenderTwo, depositAmount);
        installmentLoanA.withdraw(positionId);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount + targetOriginationAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount,
            expectedAccruals: 0
        });

        (installmentPayment, earnings) = installmentPaymentFor(
            targetOriginationAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        assertTickState({
            rate: _5p,
            expectedDepositedAmount: targetOriginationAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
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
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawFilledTickIssuedPhase() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, 10 * ONE, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(10 * ONE, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        installmentLoanA.withdraw(0);
    }

    function testWithdrawAfterRepayAndAllInstallmentsPaidFullyFilledTickSeveralPositions(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, targetOriginationAmount / 3);

        vm.startPrank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        vm.stopPrank();
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(depositAmount * 3, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            depositAmount * 3,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: (installmentPayment * totalPaymentCount) / 3,
            expectedRepartitionBorrowedAmount: depositAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        vm.prank(borrower, borrower);
        installmentLoanA.repay();
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: (installmentPayment * totalPaymentCount) / 3,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: (installmentPayment * totalPaymentCount) / 3,
            positionExists: true
        });

        vm.roll(block.number + 1);

        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = (totalPaymentCount * depositAmount).mul(installmentPayment).div(
            3 * depositAmount
        );
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawAfterRepayAndAllInstallmentsPaidPartiallyFilledTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(targetOriginationAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            targetOriginationAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: installmentPayment * totalPaymentCount + depositAmount - targetOriginationAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount,
            positionExists: true
        });
        vm.prank(borrower, borrower);
        installmentLoanA.repay();
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: installmentPayment * totalPaymentCount + depositAmount - targetOriginationAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount + totalPaymentCount * earnings,
            positionExists: true
        });

        vm.roll(block.number + 1);

        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount - targetOriginationAmount).div(
            depositAmount
        ) + (totalPaymentCount * depositAmount).mul(installmentPayment).div(depositAmount);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testSomeWithdrawalsAfterSomeInstallmentsAlreadyPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkipped
    ) public {
        timeSkipped = bound(timeSkipped, paymentPeriod, poolAConfigs.loanDuration / 3);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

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
        skip(timeSkipped);

        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            (timeSkipped / paymentPeriod),
            (timeSkipped / paymentPeriod) * installmentPayment,
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(
            positionOne,
            lenderOne,
            depositOne.mul(depositOne - borrowAmount).div(depositOne) +
                ((timeSkipped / paymentPeriod) * depositOne).mul(installmentPayment).div(depositOne)
        );
        vm.prank(lenderOne);
        vm.roll(2);
        installmentLoanA.withdraw(positionOne);

        skip(timeSkipped);
        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            ((timeSkipped * 2) / paymentPeriod),
            (((timeSkipped * 2) / paymentPeriod) - (timeSkipped / paymentPeriod)) * installmentPayment,
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(
            positionOne,
            lenderOne,
            ((((timeSkipped * 2) / paymentPeriod) - (timeSkipped / paymentPeriod)) * depositOne)
                .mul(installmentPayment)
                .div(depositOne)
        );
        vm.prank(lenderOne);
        vm.roll(2);
        installmentLoanA.withdraw(positionOne);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount - ((timeSkipped * 2) / paymentPeriod) * (installmentPayment - earnings),
            expectedAccruals: (((timeSkipped * 2) - ((timeSkipped * 2) / paymentPeriod) * paymentPeriod) * earnings) /
                paymentPeriod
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
            expectedHasPartiallyWithdrawn: borrowAmount < depositOne ? true : false,
            expectedNumberOfPaymentsWithdrawn: ((timeSkipped * 2) / paymentPeriod),
            expectedCurrentValue: borrowAmount -
                ((timeSkipped * 2) / paymentPeriod) *
                (installmentPayment - earnings) +
                (((timeSkipped * 2) - ((timeSkipped * 2) / paymentPeriod) * paymentPeriod) * earnings) /
                paymentPeriod,
            expectedRepartitionBorrowedAmount: borrowAmount -
                ((timeSkipped * 2) / paymentPeriod) *
                (installmentPayment - earnings),
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawAfterRepayFullyFilledTickMultiplePositions(
        uint256 depositAmountOne,
        uint256 depositAmountTwo,
        uint256 depositAmountThree
    ) public {
        depositAmountOne = bound(depositAmountOne, minDepositAmount, targetOriginationAmount / 3);
        depositAmountTwo = bound(depositAmountTwo, minDepositAmount, targetOriginationAmount / 3);
        depositAmountThree = bound(depositAmountThree, minDepositAmount, targetOriginationAmount / 3);

        vm.prank(lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositAmountOne, lenderOne);
        vm.prank(lenderTwo);
        uint256 positionTwo = installmentLoanA.deposit(_5p, depositAmountTwo, lenderTwo);
        vm.prank(lenderThree);
        uint256 positionThree = installmentLoanA.deposit(_5p, depositAmountThree, lenderThree);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        uint256 totalDepositAmount = depositAmountOne + depositAmountTwo + depositAmountThree;

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(totalDepositAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        vm.roll(block.number + 1);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            totalDepositAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        uint256 expectedWithdrawnAmount = depositAmountOne.mul(totalPaymentCount * installmentPayment).div(
            totalDepositAmount
        );
        uint256 expectedCurrentValuePositionTwo = depositAmountTwo.mul(totalPaymentCount * installmentPayment).div(
            totalDepositAmount
        );
        uint256 expectedCurrentValuePositionThree = depositAmountThree.mul(totalPaymentCount * installmentPayment).div(
            totalDepositAmount
        );

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionOne);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: totalDepositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: totalDepositAmount,
            expectedBorrowedAmount: totalDepositAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });
        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
        positionId = positionTwo;
        assertPositionState({
            expectedDepositedAmount: depositAmountTwo,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValuePositionTwo,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValuePositionTwo,
            positionExists: true
        });
        positionId = positionThree;
        assertPositionState({
            expectedDepositedAmount: depositAmountThree,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValuePositionThree,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValuePositionThree,
            positionExists: true
        });
    }

    function testWithdrawAfterRepayForPartialFilledTickDepositBelowTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minOriginationAmount + 1, targetOriginationAmount);
        borrowAmount = bound(borrowAmount, minOriginationAmount, depositAmount - 1);

        vm.prank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        uint256 expectedWithdrawnAmount = expectedUnborrowed +
            depositAmount.mul(totalPaymentCount * installmentPayment).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedWithdrawnAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedWithdrawnAmount,
            positionExists: false
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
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
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawAfterRepayForPartialFilledTickDepositAboveTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 1, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        uint256 expectedWithdrawnAmount = expectedUnborrowed +
            depositAmount.mul(totalPaymentCount * installmentPayment).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedWithdrawnAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedWithdrawnAmount,
            positionExists: false
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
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
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawAfterRepayForPartialFilledTickWithPartialWithdrawalTrueDepositsBelowTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minOriginationAmount + 2, targetOriginationAmount);
        ///@dev we deduct 2 as opposed to 1 to guarantee a partial borrow which doesnt not return zero when withdrawing withdrawable part
        borrowAmount = bound(borrowAmount, minOriginationAmount, depositAmount - 2);
        vm.prank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: borrowAmount + expectedUnborrowed,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: expectedUnborrowed,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedUnborrowed);
        installmentLoanA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        uint256 expectedWithdrawnAmount = depositAmount.mul(totalPaymentCount * installmentPayment).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedWithdrawnAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedWithdrawnAmount,
            positionExists: true
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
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

        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawAfterRepayForPartialFilledTickWithPartialWithdrawalTrueDepositsAboveTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 2, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: borrowAmount + expectedUnborrowed,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: expectedUnborrowed,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedUnborrowed);
        installmentLoanA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(totalPaymentCount * installmentPayment).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedWithdrawnAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedWithdrawnAmount,
            positionExists: true
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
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

        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawAfterLateRepay(uint256 depositAmount, uint256 borrowAmount, uint256 timeIntoLateRepay) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        timeIntoLateRepay = bound(timeIntoLateRepay, 1, SECONDS_PER_YEAR);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(installmentLoanB), _5p);

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        // Repay
        skip(poolBConfigs.loanDuration + timeIntoLateRepay);
        vm.prank(borrower, borrower);
        installmentLoanB.repay();

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );
        uint256 expectedRepaidAmountWithLateRepay = ((installmentPayment - earnings) *
            totalPaymentCount *
            timeIntoLateRepay).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE);
        uint256 expectedFees = (totalPaymentCount * depositAmount).mul(earnings).div(depositAmount).mul(ONE).mul(_5p);

        ///@dev replicate the imprecision from src code by muliplying and deviding same amount
        uint256 repaidAmount = expectedUnborrowed +
            depositAmount.mul(expectedRepaidAmountWithLateRepay).div(depositAmount) +
            (totalPaymentCount * depositAmount).mul(installmentPayment).div(depositAmount);

        uint256 expectedWithdrawnAmount = repaidAmount - expectedFees;

        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanB.withdraw(positionId);

        instanceAddress = address(installmentLoanB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepaidAmountWithLateRepay,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawWithFees(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(installmentLoanB), _5p);

        vm.startPrank(governance, governance);
        vm.stopPrank();
        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        // Repay
        skip(poolBConfigs.loanDuration);
        vm.prank(borrower, borrower);
        installmentLoanB.repay();

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );
        uint256 expectedFees = (totalPaymentCount * depositAmount).mul(earnings).div(depositAmount).mul(ONE).mul(_5p);

        ///@dev replicate the imprecision from src code by muliplying and deviding same amount
        uint256 expectedWithdrawnAmount = expectedUnborrowed +
            (totalPaymentCount * depositAmount).mul(installmentPayment).div(depositAmount) -
            expectedFees;

        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        installmentLoanB.withdraw(positionId);

        instanceAddress = address(installmentLoanB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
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
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawCancelledPhaseDepositOverTargetOriginationAmount(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 1, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);
        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(targetOriginationAmount, ONE) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;

        instanceAddress = address(installmentLoanB);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedAmountToWithdraw,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedAmountToWithdraw,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        vm.roll(block.number + 1);
        emit Withdrawn(0, lenderOne, expectedAmountToWithdraw);
        installmentLoanB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: expectedRepaidAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testWithdrawCancelledPhaseDepositBelowTargetOriginationAmount(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, targetOriginationAmount);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);

        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        instanceAddress = address(installmentLoanB);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedAmountToWithdraw,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedAmountToWithdraw,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        vm.roll(block.number + 1);
        emit Withdrawn(0, lenderOne, expectedAmountToWithdraw);
        installmentLoanB.withdraw(positionId);

        instanceAddress = address(installmentLoanB);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: expectedRepaidAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertPositionState({
            expectedDepositedAmount: 0,
            expectedRate: 0,
            expectedDepositBlockNumber: 0,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: 0,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: 0,
            positionExists: false
        });
    }

    function testStartNonStandardProcedureWithdrawRevert() public {
        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(installmentLoanA)
        );

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 10 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(10 ether, borrower);

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(installmentLoanA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        installmentLoanA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        installmentLoanA.executeTimelock();
        vm.stopPrank();

        // Withdraw
        vm.roll(block.number + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        installmentLoanA.withdraw(positionId);
    }

    /////////////////////////////////
    // Partial Withdraw unit tests //
    /////////////////////////////////

    function testPartialWithdrawNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 1 ether, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        installmentLoanA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawTimeLock() public {
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 1 ether, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        installmentLoanA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawAmountTooLarge(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, ONE + 1, HUNDRED_BILLION);
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LARGE.selector);
        installmentLoanA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawDuringBookBuildingPhase() public {
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        installmentLoanA.enableOriginationPhase();

        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawDuringIssuedPhase() public {
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        installmentLoanA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        installmentLoanA.borrow(1 ether, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        installmentLoanA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawAmountTooLow(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, 0, ONE - 1);
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, ONE, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LOW.selector);
        installmentLoanA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawRemainingAmountTooLow(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, ONE + 1, 2 * ONE - 1);
        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, 2 * ONE, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_REMAINING_AMOUNT_TOO_LOW.selector);
        installmentLoanA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.startPrank(lenderOne);
        positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit PartiallyWithdrawn(0, lenderOne, withdrawAmount);
        installmentLoanA.withdraw(positionId, withdrawAmount);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount - withdrawAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount - withdrawAmount,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount - withdrawAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount - withdrawAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount - withdrawAmount,
            positionExists: true
        });
    }
}
