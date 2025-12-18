// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/custodian/PoolCustodian.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract BulletLenderWithdrawTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletLenderWithdrawTest contract');
        instanceAddress = address(bulletA);
    }

    function testWithdrawOfNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        bulletA.withdraw(positionId);
    }

    function testWithdrawOfNotExistingPosition(uint256 positionId) public {
        positionId = bound(positionId, 1, type(uint256).max);
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert('NOT_MINTED');
        vm.prank(lenderOne);
        bulletA.withdraw(5);
    }

    function testWithdrawTimelocked() public {
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        (, , uint256 depositBlockNumber, , ) = bulletA.positions(positionId);
        vm.roll(depositBlockNumber);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        bulletA.withdraw(positionId);
    }

    function testWithdrawOriginationPhaseNotAllowed() public {
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        bulletA.enableOriginationPhase();
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.roll(block.number + 1);
        bulletA.withdraw(positionId);
    }

    function testWithdrawBookBuildingPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, true, false);
        emit Transfer(lenderOne, address(0), 0);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(positionId, lenderOne, depositAmount);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: 0,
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

    function testWithdrawPartiallyFilledTickIssuedPhase(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: borrowAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawPartiallyFilledTickDoubleWithdrawAttempt(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        bulletA.withdraw(positionId);

        // Second withdraw should fail
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId);
    }

    function testWithdrawUnfilledTickIssuedPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        vm.prank(lenderTwo);
        positionId = bulletA.deposit(_6p, depositAmount, lenderTwo);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(depositAmount, borrower);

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
        emit Withdrawn(positionId, lenderTwo, depositAmount);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount * 2,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: depositAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: depositAmount,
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
        uint256 positionId = bulletA.deposit(_5p, minOriginationAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(minOriginationAmount, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        bulletA.withdraw(positionId);
    }

    function testWithdrawAfterRepayFullyFilledTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(depositAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedRepaidAmount = depositAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(positionId, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: depositAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: depositAmount,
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

    function testWithdrawAfterRepayFullyFilledTickMultiplePositions(
        uint256 depositAmountOne,
        uint256 depositAmountTwo,
        uint256 depositAmountThree
    ) public {
        depositAmountOne = bound(depositAmountOne, minDepositAmount, targetOriginationAmount / 3);
        depositAmountTwo = bound(depositAmountTwo, minDepositAmount, targetOriginationAmount / 3);
        depositAmountThree = bound(depositAmountThree, minDepositAmount, targetOriginationAmount / 3);

        vm.prank(lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositAmountOne, lenderOne);
        vm.prank(lenderTwo);
        uint256 positionTwo = bulletA.deposit(_5p, depositAmountTwo, lenderTwo);
        vm.prank(lenderThree);
        uint256 positionThree = bulletA.deposit(_5p, depositAmountThree, lenderThree);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        uint256 totalDepositAmount = depositAmountOne + depositAmountTwo + depositAmountThree;

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(totalDepositAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedRepaidAmount = totalDepositAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmountOne.mul(expectedRepaidAmount).div(totalDepositAmount);
        uint256 expectedCurrentValuePositionTwo = depositAmountTwo.mul(expectedRepaidAmount).div(totalDepositAmount);
        uint256 expectedCurrentValuePositionThree = depositAmountThree.mul(expectedRepaidAmount).div(
            totalDepositAmount
        );

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        bulletA.withdraw(positionOne);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: totalDepositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: totalDepositAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: totalDepositAmount,
            expectedBorrowedAmount: totalDepositAmount,
            expectedRepaidAmount: expectedRepaidAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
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
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 expectedRepaidAmount = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmount + depositAmount - borrowAmount,
            expectedRepartitionBorrowedAmount: expectedRepaidAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: false
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount + expectedUnborrowed);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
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

    function testWithdrawAfterRepayForPartialFilledTickDepositAboveTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 1, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 expectedRepaidAmount = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmount + depositAmount - borrowAmount,
            expectedRepartitionBorrowedAmount: expectedRepaidAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: false
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount + expectedUnborrowed);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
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

    function testWithdrawAfterRepayForPartialFilledTickWithPartialWithdrawalTrueDepositsBelowTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minOriginationAmount + 2, targetOriginationAmount);
        ///@dev we deduct 2 as opposed to 1 to guarantee a partial borrow which doesnt not return zero when withdrawing withdrawable part
        borrowAmount = bound(borrowAmount, minOriginationAmount, depositAmount - 2);
        vm.prank(lenderOne);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);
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
        bulletA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        uint256 expectedRepaidAmount = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmount,
            positionExists: true
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);

        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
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

    function testWithdrawAfterRepayForPartialFilledTickWithPartialWithdrawalTrueDepositsAboveTargetOrigination(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 2, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);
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
        bulletA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        bulletA.repay();

        uint256 expectedRepaidAmount = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE)
        );
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmount,
            positionExists: true
        });

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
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

    function testWithdrawAfterLateRepayAndInterestFees(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        timeIntoLateRepay = bound(timeIntoLateRepay, 1, SECONDS_PER_YEAR);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(bulletB), _5p);

        vm.prank(lenderOne);
        positionId = bulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        // Repay
        skip(poolBConfigs.loanDuration + timeIntoLateRepay);
        vm.prank(borrower, borrower);
        bulletB.repay();

        uint256 expectedRepaidAmount = borrowAmount +
            accrualsFor({amount: borrowAmount, duration: poolBConfigs.loanDuration, rate: _5p, denominator: ONE});

        uint256 expectedRepaidAmountWithLateRepay = expectedRepaidAmount +
            accrualsFor({amount: expectedRepaidAmount, duration: timeIntoLateRepay, rate: 0.1 ether, denominator: ONE});

        uint256 expectedFees = (expectedRepaidAmountWithLateRepay - borrowAmount).mul(_5p);

        ///@dev replicate the imprecision from src code by muliplying and deviding same amount
        uint256 expectedWithdrawnAmount = depositAmount.mul(expectedRepaidAmountWithLateRepay - expectedFees).div(
            depositAmount
        ) + expectedUnborrowed;

        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        bulletB.withdraw(positionId);

        instanceAddress = address(bulletB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepaidAmountWithLateRepay - expectedFees,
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

    function testWithdrawCancelledPhaseDepositOverTargetOriginationAmount(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 1, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = bulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);
        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(targetOriginationAmount, ONE) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        instanceAddress = address(bulletB);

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
        bulletB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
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
        bulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = bulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);

        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);

        instanceAddress = address(bulletB);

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
        bulletB.withdraw(positionId);

        instanceAddress = address(bulletB);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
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
        token = new FreeERC20();
        PoolCustodian custodian = new PoolCustodian(rolesManagerA, token);
        vm.mockCall(address(bulletA), abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(bulletA)
        );

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = bulletA.deposit(_5p, 10 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(10 ether, borrower);

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(bulletA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        bulletA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        bulletA.executeTimelock();
        vm.stopPrank();

        // Withdraw
        vm.roll(block.number + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        bulletA.withdraw(positionId);
    }

    /////////////////////////////////
    // Partial Withdraw unit tests //
    /////////////////////////////////

    function testPartialWithdrawNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        bulletA.withdraw(positionId, minDepositAmount / 2);
    }

    function testPartialWithdrawTimeLock() public {
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        bulletA.withdraw(positionId, minDepositAmount / 2);
    }

    function testPartialWithdrawAmountTooLarge(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, depositAmount + 1, HUNDRED_BILLION + 1);
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LARGE.selector);
        bulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawAmountTooLow(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, 0, minDepositAmount - 1);
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, ONE, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LOW.selector);
        bulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawRemainingAmountTooLow(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, depositAmount - minDepositAmount + 1, depositAmount);
        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_REMAINING_AMOUNT_TOO_LOW.selector);
        bulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawDuringBookBuildingPhase(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        bulletA.enableOriginationPhase();

        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawDuringIssuedPhase(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, targetOriginationAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        bulletA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        bulletA.borrow(depositAmount, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        bulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.startPrank(lenderOne);
        positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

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
        bulletA.withdraw(positionId, withdrawAmount);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.BOOK_BUILDING,
            expectedDeposits: depositAmount - withdrawAmount,
            expectedTotalPaymentsCount: 0,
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
