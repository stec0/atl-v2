// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract CouponBulletLenderWithdrawTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletLenderWithdrawTest contract');
        instanceAddress = address(couponBulletA);
    }

    function testWithdrawOfNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        couponBulletA.withdraw(positionId);
    }

    function testWithdrawOfNotExistingPosition(uint256 positionId) public {
        positionId = bound(positionId, 1, type(uint256).max);
        vm.prank(lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert('NOT_MINTED');
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId);
    }

    function testWithdrawTimelocked() public {
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        (, , uint256 depositBlockNumber, , ) = couponBulletA.positions(positionId);
        vm.roll(depositBlockNumber);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        couponBulletA.withdraw(positionId);
    }

    function testWithdrawOriginationPhaseNotAllowed() public {
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        couponBulletA.enableOriginationPhase();
        vm.prank(lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.roll(block.number + 1);
        couponBulletA.withdraw(positionId);
    }

    function testWithdrawBookBuildingPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, true, false);
        emit Transfer(lenderOne, address(0), 0);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(positionId, lenderOne, depositAmount);
        couponBulletA.withdraw(positionId);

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
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(targetOriginationAmount, borrower);

        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount - targetOriginationAmount).div(depositAmount);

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

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        couponBulletA.withdraw(positionId);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        uint256 expectedPaymentAmount = targetOriginationAmount.mul(_5p / totalPaymentCount);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: targetOriginationAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawPartiallyFilledTickDoubleWithdrawAttempt(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        couponBulletA.withdraw(positionId);

        // Second withdraw should fail
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId);
    }

    function testWithdrawPartiallyFilledTickIssuedPhaseWithOneCouponPaid(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount + 5 * ONE, HUNDRED_BILLION);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(targetOriginationAmount, borrower);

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
        couponBulletA.makePaymentsDue();

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = targetOriginationAmount.mul(
            (_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + expectedPaymentAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount + expectedPaymentAmount,
            positionExists: true
        });
        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount - targetOriginationAmount).div(
            depositAmount
        ) + depositAmount.mul(expectedPaymentAmount).div(depositAmount);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        couponBulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number - 1,
            expectedHasPartiallyWithdrawn: true,
            expectedNumberOfPaymentsWithdrawn: 1,
            expectedCurrentValue: targetOriginationAmount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testWithdrawUnfilledTickIssuedPhase(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        couponBulletA.deposit(_5p, targetOriginationAmount, lenderOne);

        vm.prank(lenderTwo);
        positionId = couponBulletA.deposit(_6p, depositAmount, lenderTwo);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(targetOriginationAmount, borrower);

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
        couponBulletA.withdraw(positionId);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount + targetOriginationAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: targetOriginationAmount,
            expectedAccruals: 0
        });
        uint256 expectedPaymentAmount = targetOriginationAmount.mul(
            (_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: targetOriginationAmount,
            expectedBorrowedAmount: targetOriginationAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        couponBulletA.deposit(_5p, 10 * ONE, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();
        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(10 * ONE, borrower);

        vm.prank(lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        couponBulletA.withdraw(0);
    }

    function testWithdrawAfterRepayAndAllCouponsPaidFullyFilledTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, targetOriginationAmount);

        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(depositAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = depositAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + expectedPaymentAmount * totalPaymentCount,
            expectedRepartitionBorrowedAmount: depositAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        vm.prank(borrower, borrower);
        couponBulletA.repay();
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + expectedPaymentAmount * totalPaymentCount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedPaymentAmount * totalPaymentCount + depositAmount,
            positionExists: true
        });

        vm.roll(block.number + 1);

        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount).div(depositAmount) +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId);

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

    function testWithdrawAfterRepayAndAllCouponsPaidPartiallyFilledTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, targetOriginationAmount, HUNDRED_BILLION);

        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(targetOriginationAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = targetOriginationAmount.mul(
            (_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + expectedPaymentAmount * totalPaymentCount,
            expectedRepartitionBorrowedAmount: targetOriginationAmount,
            expectedRepartitionWithdrawable: depositAmount - targetOriginationAmount,
            positionExists: true
        });
        vm.prank(borrower, borrower);
        couponBulletA.repay();
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount + expectedPaymentAmount * totalPaymentCount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedPaymentAmount * totalPaymentCount + depositAmount,
            positionExists: true
        });

        vm.roll(block.number + 1);

        /// @dev replicate src arithetic to have same rounding precision loss
        uint256 expectedWithdrawnAmount = depositAmount.mul(depositAmount).div(depositAmount) +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId);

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

    function testSomeWithdrawalsAfterSomeCouponAlreadyPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkipped
    ) public {
        timeSkipped = bound(timeSkipped, paymentPeriod, poolAConfigs.loanDuration / 3);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);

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
        skip(timeSkipped);

        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            (timeSkipped / paymentPeriod),
            (timeSkipped / paymentPeriod) * expectedPaymentAmount,
            0
        );
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(
            positionOne,
            lenderOne,
            depositOne.mul(depositOne - borrowAmount).div(depositOne) +
                ((timeSkipped / paymentPeriod) * depositOne).mul(expectedPaymentAmount).div(depositOne)
        );
        vm.prank(lenderOne);
        vm.roll(2);
        couponBulletA.withdraw(positionOne);

        skip(timeSkipped);
        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            ((timeSkipped * 2) / paymentPeriod),
            (((timeSkipped * 2) / paymentPeriod) - (timeSkipped / paymentPeriod)) * expectedPaymentAmount,
            0
        );
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(
            positionOne,
            lenderOne,
            ((((timeSkipped * 2) / paymentPeriod) - (timeSkipped / paymentPeriod)) * depositOne)
                .mul(expectedPaymentAmount)
                .div(depositOne)
        );
        vm.prank(lenderOne);
        vm.roll(2);
        couponBulletA.withdraw(positionOne);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: (((timeSkipped * 2) - ((timeSkipped * 2) / paymentPeriod) * paymentPeriod) *
                expectedPaymentAmount) / paymentPeriod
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
            expectedHasPartiallyWithdrawn: borrowAmount < depositOne ? true : false,
            expectedNumberOfPaymentsWithdrawn: ((timeSkipped * 2) / paymentPeriod),
            expectedCurrentValue: borrowAmount +
                (((timeSkipped * 2) - ((timeSkipped * 2) / paymentPeriod) * paymentPeriod) * expectedPaymentAmount) /
                paymentPeriod,
            expectedRepartitionBorrowedAmount: borrowAmount,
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
        uint256 positionOne = couponBulletA.deposit(_5p, depositAmountOne, lenderOne);
        vm.prank(lenderTwo);
        uint256 positionTwo = couponBulletA.deposit(_5p, depositAmountTwo, lenderTwo);
        vm.prank(lenderThree);
        uint256 positionThree = couponBulletA.deposit(_5p, depositAmountThree, lenderThree);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        uint256 totalDepositAmount = depositAmountOne + depositAmountTwo + depositAmountThree;

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(totalDepositAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        vm.roll(block.number + 1);

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = totalDepositAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedWithdrawnAmount = depositAmountOne.mul(totalDepositAmount).div(totalDepositAmount) +
            depositAmountOne.mul(totalPaymentCount * expectedPaymentAmount).div(totalDepositAmount);
        uint256 expectedCurrentValuePositionTwo = depositAmountTwo.mul(totalDepositAmount).div(totalDepositAmount) +
            depositAmountTwo.mul(totalPaymentCount * expectedPaymentAmount).div(totalDepositAmount);
        uint256 expectedCurrentValuePositionThree = depositAmountThree.mul(totalDepositAmount).div(totalDepositAmount) +
            depositAmountThree.mul(totalPaymentCount * expectedPaymentAmount).div(totalDepositAmount);

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionOne);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: totalDepositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: totalDepositAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: totalDepositAmount,
            expectedBorrowedAmount: totalDepositAmount,
            expectedRepaidAmount: totalDepositAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedWithdrawnAmount = expectedUnborrowed +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount) +
            depositAmount.mul(borrowAmount).div(depositAmount);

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
        couponBulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        vm.roll(block.number + 1);

        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedWithdrawnAmount = expectedUnborrowed +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount) +
            depositAmount.mul(borrowAmount).div(depositAmount);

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
        couponBulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        ///@dev we deduct 2 as opposed to 1 to guarantee a partial borrow which doesnt not return zero when withdrawing unborrowed part
        borrowAmount = bound(borrowAmount, minOriginationAmount, depositAmount - 2);
        vm.prank(lenderOne);
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);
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
        couponBulletA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedWithdrawnAmount = depositAmount.mul(borrowAmount).div(depositAmount) +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount);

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
        couponBulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);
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
        couponBulletA.withdraw(positionId);

        // Repay
        skip(poolAConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletA.repay();
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedWithdrawnAmount = depositAmount.mul(borrowAmount).div(depositAmount) +
            depositAmount.mul(totalPaymentCount * expectedPaymentAmount).div(depositAmount);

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
        couponBulletA.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();
        vm.startPrank(governance, governance);
        feesController.setInterestFeesRate(address(couponBulletB), _5p);
        vm.stopPrank();
        vm.prank(lenderOne);
        positionId = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        // Repay
        skip(poolBConfigs.loanDuration + timeIntoLateRepay);
        vm.prank(borrower, borrower);
        couponBulletB.repay();

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedRepaidAmountWithLateRepay = borrowAmount +
            (borrowAmount * timeIntoLateRepay).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE);
        uint256 expectedFees = (totalPaymentCount * depositAmount)
            .mul(expectedPaymentAmount)
            .div(depositAmount)
            .mul(ONE)
            .mul(_5p);

        ///@dev replicate the imprecision from src code by muliplying and deviding same amount
        uint256 repaidAmount = depositAmount.mul(expectedRepaidAmountWithLateRepay).div(depositAmount) +
            expectedUnborrowed +
            (totalPaymentCount * depositAmount).mul(expectedPaymentAmount).div(depositAmount);

        uint256 expectedWithdrawnAmount = repaidAmount - expectedFees;

        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        couponBulletB.withdraw(positionId);

        instanceAddress = address(couponBulletB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepaidAmountWithLateRepay,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();
        vm.startPrank(governance, governance);
        feesController.setInterestFeesRate(address(couponBulletB), _5p);

        vm.stopPrank();
        vm.prank(lenderOne);
        positionId = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);
        uint256 expectedUnborrowed = depositAmount.mul(depositAmount - borrowAmount).div(depositAmount);

        // Repay
        skip(poolBConfigs.loanDuration);
        vm.prank(borrower, borrower);
        couponBulletB.repay();

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        uint256 expectedFees = (totalPaymentCount * depositAmount)
            .mul(expectedPaymentAmount)
            .div(depositAmount)
            .mul(ONE)
            .mul(_5p);

        ///@dev replicate the imprecision from src code by muliplying and deviding same amount
        uint256 expectedWithdrawnAmount = depositAmount.mul(borrowAmount).div(depositAmount) +
            expectedUnborrowed +
            (totalPaymentCount * depositAmount).mul(expectedPaymentAmount).div(depositAmount) -
            expectedFees;

        vm.roll(block.number + 1);
        vm.expectEmit(true, true, false, true);
        emit Withdrawn(0, lenderOne, expectedWithdrawnAmount);
        vm.prank(lenderOne);
        couponBulletB.withdraw(positionId);

        instanceAddress = address(couponBulletB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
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
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);
        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(targetOriginationAmount, ONE) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        instanceAddress = address(couponBulletB);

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
        couponBulletB.withdraw(positionId);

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
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();
        vm.prank(governance, governance);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);

        uint256 expectedRepaidAmount = uint256(0.02 ether).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 totalPaymentCount = poolAConfigs.loanDuration / paymentPeriod;

        instanceAddress = address(couponBulletB);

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
        couponBulletB.withdraw(positionId);

        instanceAddress = address(couponBulletB);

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
            address(couponBulletA)
        );

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 10 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(10 ether, borrower);

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(couponBulletA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        couponBulletA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        couponBulletA.executeTimelock();
        vm.stopPrank();

        // Withdraw
        vm.roll(block.number + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE.selector);
        couponBulletA.withdraw(positionId);
    }

    /////////////////////////////////
    // Partial Withdraw unit tests //
    /////////////////////////////////

    function testPartialWithdrawNotOwnedPosition() public {
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 1 ether, lenderOne);
        vm.prank(lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_MGMT_ONLY_OWNER.selector);
        couponBulletA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawTimeLock() public {
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 1 ether, lenderOne);
        vm.expectRevert(LoanErrors.LOAN_TIMELOCK.selector);
        couponBulletA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawAmountTooLarge(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, ONE + 1, HUNDRED_BILLION);
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LARGE.selector);
        couponBulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawDuringBookBuildingPhase() public {
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        couponBulletA.enableOriginationPhase();

        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawDuringIssuedPhase() public {
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 1 ether, lenderOne);
        vm.roll(block.number + 1);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.prank(governance, governance);
        couponBulletA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        couponBulletA.borrow(1 ether, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        vm.prank(lenderOne);
        couponBulletA.withdraw(positionId, 0.5 ether);
    }

    function testPartialWithdrawAmountTooLow(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, 0, ONE - 1);
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, ONE, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LOW.selector);
        couponBulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawRemainingAmountTooLow(uint256 withdrawAmount) public {
        withdrawAmount = bound(withdrawAmount, ONE + 1, 2 * ONE - 1);
        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, 2 * ONE, lenderOne);
        vm.roll(block.number + 1);
        vm.expectRevert(LoanErrors.LOAN_REMAINING_AMOUNT_TOO_LOW.selector);
        couponBulletA.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.startPrank(lenderOne);
        positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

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
        couponBulletA.withdraw(positionId, withdrawAmount);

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
