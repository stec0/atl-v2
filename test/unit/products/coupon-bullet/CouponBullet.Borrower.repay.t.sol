// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTypes.sol';

contract CouponBulletBorrowersRepayTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;
    uint256 expectedPaymentAmount;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletBorrowersRepayTest contract');
        instanceAddress = address(couponBulletA);
    }

    function testRepayBorrowerNotAllowed() public {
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

        // Repay
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        couponBulletA.repay();
    }

    function testRepayNotAllowedBeforeRepaymentPeriod() public {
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

        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_REPAY_TOO_EARLY.selector);
        couponBulletA.repay();
    }

    function testRepayDuringRepaymentPeriodNoCouponsPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkip
    ) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeSkip = bound(
            timeSkip,
            poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration,
            poolAConfigs.loanDuration - 1
        );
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

        // Repay
        skip(timeSkip);

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, borrowAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, borrowAmount, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount, totalPaymentCount * expectedPaymentAmount, 0);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        uint256 expectedCurrentValue = depositOne + totalPaymentCount * expectedPaymentAmount;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testRepayDuringRepaymentPeriodSomeCouponAlreadyPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkipped
    ) public {
        timeSkipped = bound(
            timeSkipped,
            paymentPeriod,
            poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration - 1
        );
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

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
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

        // Repay
        skip(poolAConfigs.loanDuration - (timeSkipped / paymentPeriod) - poolAConfigs.repaymentPeriodDuration / 2);

        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, borrowAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, borrowAmount, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            totalPaymentCount,
            (totalPaymentCount - (timeSkipped / paymentPeriod)) * expectedPaymentAmount,
            0
        );
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        uint256 expectedCurrentValue = depositOne + totalPaymentCount * expectedPaymentAmount;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testRepayAtMaturityNoCouponsPaid(uint256 depositOne, uint256 borrowAmount) public {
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

        // Repay
        skip(poolAConfigs.loanDuration);

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, borrowAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, borrowAmount, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount, totalPaymentCount * expectedPaymentAmount, 0);
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        uint256 expectedCurrentValue = depositOne + totalPaymentCount * expectedPaymentAmount;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testRepayAtMaturitySomeCouponsAlreadyPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkipped
    ) public {
        timeSkipped = bound(
            timeSkipped,
            paymentPeriod,
            poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration - 1
        );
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
        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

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

        // Repay
        skip(poolAConfigs.loanDuration - (timeSkipped / paymentPeriod));
        uint256 expectedCurrentValue = depositOne + totalPaymentCount * expectedPaymentAmount;
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, borrowAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, borrowAmount, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            totalPaymentCount,
            (totalPaymentCount - (timeSkipped / paymentPeriod)) * expectedPaymentAmount,
            0
        );
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: borrowAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testLateRepay(uint256 depositOne, uint256 borrowAmount, uint256 timeDeltaIntoLateRepay) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, SECONDS_PER_YEAR);
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(couponBulletB), _5p);

        vm.prank(lenderOne, lenderOne);
        couponBulletB.deposit(_5p, depositOne, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        uint256 expectedLateRepayAmount = borrowAmount +
            (borrowAmount * timeDeltaIntoLateRepay).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE);

        uint256 expectedFees = (totalPaymentCount * expectedPaymentAmount).mul(_5p);
        uint256 expectedCurrentValue = depositOne -
            borrowAmount +
            expectedLateRepayAmount +
            totalPaymentCount *
            expectedPaymentAmount;

        // Repay
        skip(poolBConfigs.loanDuration + timeDeltaIntoLateRepay);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedLateRepayAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, expectedLateRepayAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PaymentMade(borrower, totalPaymentCount, totalPaymentCount * expectedPaymentAmount, expectedFees);

        vm.prank(borrower, borrower);
        couponBulletB.repay();

        instanceAddress = address(couponBulletB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedLateRepayAmount,
            expectedSinglePaymentAmount: expectedPaymentAmount,
            expectedSinglePaymentEarnings: expectedPaymentAmount
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testLateRepaySomeCouponsAlreadyPaid(uint256 depositOne, uint256 borrowAmount, uint256 timeSkipped) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeSkipped = bound(
            timeSkipped,
            paymentPeriod,
            poolBConfigs.loanDuration - poolBConfigs.repaymentPeriodDuration - 1
        );
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(couponBulletB), _5p);
        vm.startPrank(governance, governance);
        couponBulletB.setFeesController(feesController);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        couponBulletB.deposit(_5p, depositOne, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);

        expectedPaymentAmount = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        skip(timeSkipped);
        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            (timeSkipped / paymentPeriod),
            (timeSkipped / paymentPeriod) * expectedPaymentAmount,
            ((timeSkipped / paymentPeriod) * expectedPaymentAmount).mul(_5p)
        );
        vm.prank(borrower, borrower);
        couponBulletB.makePaymentsDue();
        uint256 timeDeltaIntoLateRepay = 1 hours;
        uint256 expectedLateRepayAmount = borrowAmount +
            (borrowAmount * timeDeltaIntoLateRepay).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE);
        {
            uint256 remainingPayments = (poolBConfigs.loanDuration / paymentPeriod) - (timeSkipped / paymentPeriod);
            uint256 expectedFees = (remainingPayments * expectedPaymentAmount).mul(_5p);
            // Repay
            skip(poolBConfigs.loanDuration - timeSkipped + timeDeltaIntoLateRepay);
            vm.expectEmit(true, true, true, true);
            emit TickRepaid(_5p, expectedLateRepayAmount, 0);
            vm.expectEmit(true, false, false, true);
            emit PrincipalRepaid(borrower, expectedLateRepayAmount, 0);
            vm.expectEmit(true, false, false, true);
            emit PaymentMade(
                borrower,
                poolBConfigs.loanDuration / paymentPeriod,
                remainingPayments * expectedPaymentAmount,
                expectedFees
            );
            vm.prank(borrower, borrower);
            couponBulletB.repay();

            instanceAddress = address(couponBulletB);
            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
                expectedDeposits: depositOne,
                expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
                expectedTotalBorrowed: borrowAmount,
                expectedAccruals: 0
            });

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositOne,
                expectedBorrowedAmount: borrowAmount,
                expectedRepaidAmount: expectedLateRepayAmount,
                expectedSinglePaymentAmount: expectedPaymentAmount,
                expectedSinglePaymentEarnings: expectedPaymentAmount
            });
        }

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne +
                expectedPaymentAmount *
                (poolBConfigs.loanDuration / paymentPeriod) +
                (expectedLateRepayAmount - borrowAmount),
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositOne +
                expectedPaymentAmount *
                (poolBConfigs.loanDuration / paymentPeriod) +
                (expectedLateRepayAmount - borrowAmount),
            positionExists: true
        });
    }

    function testNonStandardPhaseRepaymentRevert() public {
        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(couponBulletA)
        );

        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, 5 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(5 ether, borrower);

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

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletA.repay();
    }
}
