// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract CouponBulletBorrowersBorrowTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletBorrowersBorrowTest contract');
        instanceAddress = address(couponBulletA);
    }

    function testBorrowOutsideOriginationPhase() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletA.borrow(ONE, borrower);
    }

    function testBorrowUnauthorizedBorrower() public {
        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        couponBulletA.borrow(ONE, borrower);
    }

    function testBorrowOriginationPhaseExpired(uint256 timestamp) public {
        timestamp = bound(timestamp, 1, 100 days);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        skip(poolAConfigs.bookBuildingPeriodDuration + timestamp);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PHASE_EXPIRED.selector);
        couponBulletA.borrow(ONE, borrower);
    }

    function testBorrowFromEmptyPool() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_LIQUIDITY.selector);
        couponBulletA.borrow(ONE, borrower);
    }

    function testBorrowWithBorrowLessThenMinOriginationAmount(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, 1, minOriginationAmount - 1);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        couponBulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowOneTick(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, expectedPaymentAmount, expectedPaymentAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        couponBulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        couponBulletA.deposit(_5p, minOriginationAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        uint256 expectedPaymentAmount = minOriginationAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, minOriginationAmount, 0, expectedPaymentAmount, expectedPaymentAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, minOriginationAmount, 0, 0);
        couponBulletA.borrow(minOriginationAmount, borrower);

        // Second Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletA.borrow(minOriginationAmount, borrower);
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
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletA.deposit(_6p, depositTwo, lenderOne);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = couponBulletA.deposit(_7p, depositThree, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        {
            // Borrow
            uint256 expectedPaymentAmountTickOne = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
            uint256 expectedPaymentAmountTickTwo = depositTwo.mul((_6p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
            uint256 expectedPaymentAmountTickThree = (borrowAmount - depositOne - depositTwo).mul(
                (_7p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
            );

            vm.prank(borrower, borrower);
            vm.expectEmit(true, true, true, true);
            emit TickBorrowed(
                _5p,
                depositOne,
                borrowAmount - depositOne,
                expectedPaymentAmountTickOne,
                expectedPaymentAmountTickOne
            );
            vm.expectEmit(true, true, true, true);
            emit TickBorrowed(
                _6p,
                depositTwo,
                borrowAmount - depositOne - depositTwo,
                expectedPaymentAmountTickTwo,
                expectedPaymentAmountTickTwo
            );
            vm.expectEmit(true, true, true, true);
            emit TickBorrowed(
                _7p,
                borrowAmount - depositOne - depositTwo,
                0,
                expectedPaymentAmountTickThree,
                expectedPaymentAmountTickThree
            );
            vm.expectEmit(true, false, false, true);
            emit Borrowed(borrower, borrowAmount, 0, 0);
            couponBulletA.borrow(borrowAmount, borrower);

            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
                expectedDeposits: depositOne + depositTwo + depositThree,
                expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
                expectedTotalBorrowed: borrowAmount,
                expectedAccruals: 0
            });

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositOne,
                expectedBorrowedAmount: depositOne,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: expectedPaymentAmountTickOne,
                expectedSinglePaymentEarnings: expectedPaymentAmountTickOne
            });
            assertTickState({
                rate: _6p,
                expectedDepositedAmount: depositTwo,
                expectedBorrowedAmount: depositTwo,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: expectedPaymentAmountTickTwo,
                expectedSinglePaymentEarnings: expectedPaymentAmountTickTwo
            });
            assertTickState({
                rate: _7p,
                expectedDepositedAmount: depositThree,
                expectedBorrowedAmount: borrowAmount - depositOne - depositTwo,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: expectedPaymentAmountTickThree,
                expectedSinglePaymentEarnings: expectedPaymentAmountTickThree
            });
        }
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
        assertPositionState({
            expectedDepositedAmount: depositThree,
            expectedRate: _7p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositThree,
            expectedRepartitionBorrowedAmount: borrowAmount - depositOne - depositTwo,
            expectedRepartitionWithdrawable: depositThree - (borrowAmount - depositOne - depositTwo),
            positionExists: true
        });
    }

    function testBorrowWithCancellationFee(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        // Escrow cancellation fee
        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        uint256 cancellationFee = uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount);
        uint256 expectedPaymentAmountTickOne = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, expectedPaymentAmountTickOne, expectedPaymentAmountTickOne);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, cancellationFee);
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);
        instanceAddress = address(couponBulletB);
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

        vm.startPrank(governance, governance);

        feesController.setBorrowingFeesRate(address(couponBulletA), borrowingFeeRate);

        // Permissions
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.stopPrank();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, expectedPaymentAmount, expectedPaymentAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, borrowAmount.mulUp(borrowingFeeRate), 0);
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);
        {
            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
                expectedDeposits: depositAmount,
                expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
                expectedTotalBorrowed: borrowAmount,
                expectedAccruals: 0
            });

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositAmount,
                expectedBorrowedAmount: borrowAmount,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: expectedPaymentAmount,
                expectedSinglePaymentEarnings: expectedPaymentAmount
            });
        }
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
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        uint256 expectedPaymentAmount = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, depositOne, 0, expectedPaymentAmount, expectedPaymentAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, depositOne, 0, 0);
        couponBulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: depositOne,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: depositOne,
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
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount > depositOne ? depositOne : borrowAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testBorrowMoreThanTargetOriginationAmountRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION - 1);
        borrowAmount = bound(borrowAmount, depositAmount + 1, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        couponBulletA.borrow(borrowAmount, borrower);
    }

    function testBorrowMoreThanDepositsRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, minOriginationAmount + minDepositAmount);
        borrowAmount = bound(borrowAmount, depositAmount + 1, targetOriginationAmount);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_TOO_HIGH.selector);
        couponBulletA.borrow(borrowAmount, borrower);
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
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, expectedPaymentAmount, expectedPaymentAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        couponBulletA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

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
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositOne - borrowAmount,
            positionExists: true
        });
    }
}
