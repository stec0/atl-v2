// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract BulletBorrowersBorrowTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletBorrowersBorrowTest contract');
        instanceAddress = address(bulletA);
    }

    function testBorrowOutsideOriginationPhase() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletA.borrow(ONE, borrower);
    }

    function testBorrowUnauthorizedBorrower() public {
        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        bulletA.borrow(ONE, borrower);
    }

    function testBorrowOriginationPhaseExpired() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PHASE_EXPIRED.selector);
        bulletA.borrow(ONE, borrower);
    }

    function testBorrowFromEmptyPool() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_LIQUIDITY.selector);
        bulletA.borrow(ONE, borrower);
    }

    function testBorrowWithBorrowLessThenMinOriginationAmount(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, 1, minOriginationAmount - 1);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        bulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowOneTick(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        bulletA.borrow(borrowAmount, borrower);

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
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowAfterBorrowFails() public {
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, minDepositAmount, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, minDepositAmount, 0, 0);
        bulletA.borrow(minDepositAmount, borrower);

        // Second Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletA.borrow(minDepositAmount, borrower);
    }

    function testBorrowThreeTicks(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 borrowAmount
    ) public {
        depositOne = bound(depositOne, minOriginationAmount, minOriginationAmount + ONE);
        depositTwo = bound(depositTwo, minOriginationAmount, minOriginationAmount + ONE);
        depositThree = bound(depositThree, minOriginationAmount, HUNDRED_BILLION);
        {
            uint256 borrowCeiling = (depositOne + depositTwo + depositThree) > targetOriginationAmount
                ? targetOriginationAmount
                : depositOne + depositTwo + depositThree;
            borrowAmount = bound(borrowAmount, depositOne + depositTwo + 1, borrowCeiling);
        }

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletA.deposit(_6p, depositTwo, lenderOne);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletA.deposit(_7p, depositThree, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, depositOne, borrowAmount - depositOne, 0, 0);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_6p, depositTwo, borrowAmount - depositOne - depositTwo, 0, 0);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_7p, borrowAmount - depositOne - depositTwo, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        bulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne + depositTwo + depositThree,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: depositOne,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: depositOne,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        positionId = positionTwo;
        assertPositionState({
            expectedDepositedAmount: depositTwo,
            expectedRate: _6p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositTwo,
            expectedRepartitionBorrowedAmount: depositTwo,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        positionId = positionThree;
        uint256 borrowedAmount = borrowAmount - depositOne - depositTwo;
        assertPositionState({
            expectedDepositedAmount: depositThree,
            expectedRate: _7p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositThree,
            expectedRepartitionBorrowedAmount: borrowedAmount,
            expectedRepartitionWithdrawable: depositThree - borrowedAmount,
            positionExists: true
        });
    }

    function testBorrowWithCancellationFee(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        // Escrow cancellation fee
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        // Borrow
        uint256 cancellationFee = uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, cancellationFee);
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);
        instanceAddress = address(bulletB);
        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowWithBorrowingFee(uint256 depositAmount, uint256 borrowAmount, uint256 borrowingFeeRate) public {
        borrowingFeeRate = bound(borrowingFeeRate, ONE / 1000, ONE - 1);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        vm.prank(governance, governance);
        feesController.setBorrowingFeesRate(address(bulletA), borrowingFeeRate);
        vm.startPrank(governance, governance);

        // Permissions
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.stopPrank();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, borrowAmount.mulUp(borrowingFeeRate), 0);
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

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

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowBelowMinOriginationAmount(uint256 depositOne, uint256 borrowAmount) public {
        depositOne = bound(depositOne, minDepositAmount, minOriginationAmount - 1);
        borrowAmount = bound(borrowAmount, depositOne, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, depositOne, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, depositOne, 0, 0);
        bulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: depositOne,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: depositOne,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount > depositOne ? depositOne : borrowAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testBorrowLessThanMinOriginationAmountRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, 0, minOriginationAmount - 1);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        bulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowMoreThanTargetOriginationAmountRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, targetOriginationAmount + 1, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        bulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowMoreThanDepositsRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, targetOriginationAmount / 2);
        borrowAmount = bound(borrowAmount, depositAmount + 1, targetOriginationAmount);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_TOO_HIGH.selector);
        bulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowBetweenMinAndTargetOriginationAmountsLessThanDeposits(
        uint256 depositOne,
        uint256 borrowAmount
    ) public {
        depositOne = bound(depositOne, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(
            borrowAmount,
            minOriginationAmount,
            targetOriginationAmount > depositOne ? depositOne : targetOriginationAmount
        );

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        bulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositOne - borrowAmount,
            positionExists: true
        });
    }
}
