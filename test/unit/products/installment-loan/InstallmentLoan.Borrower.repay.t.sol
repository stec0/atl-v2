// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTypes.sol';

contract InstallmentLoanBorrowersRepayTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    uint256 installmentPayment;
    uint256 earnings;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanBorrowersRepayTest contract');
        instanceAddress = address(installmentLoanA);
    }

    function testRepayBorrowerNotAllowed() public {
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(minDepositAmount, borrower);

        // Repay
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        installmentLoanA.repay();
    }

    function testRepayNotAllowedBeforeRepaymentPeriod(uint256 timeSkipped) public {
        timeSkipped = bound(timeSkipped, 0, poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration - 1);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(minDepositAmount, borrower);
        skip(timeSkipped);
        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_REPAY_TOO_EARLY.selector);
        installmentLoanA.repay();
    }

    function testRepayDuringRepaymentPeriodNoInstallmentsPaid(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeSkip
    ) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        timeSkip = bound(
            timeSkip,
            poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration,
            poolAConfigs.loanDuration - 1
        );
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);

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
        skip(timeSkip);

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;

        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, 0, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount, totalPaymentCount * installmentPayment, 0);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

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
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount - borrowAmount + totalPaymentCount * installmentPayment,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount + totalPaymentCount * installmentPayment,
            positionExists: true
        });
    }

    function testRepayDuringRepaymentPeriodSomeInstallmentsAlreadyPaid(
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
        installmentLoanA.deposit(_5p, depositOne, lenderOne);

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

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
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

        // Repay
        skip(poolAConfigs.loanDuration - (timeSkipped / paymentPeriod) - poolAConfigs.repaymentPeriodDuration / 2);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, 0, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            totalPaymentCount,
            (totalPaymentCount - (timeSkipped / paymentPeriod)) * installmentPayment,
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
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
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne - borrowAmount + totalPaymentCount * installmentPayment,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositOne - borrowAmount + totalPaymentCount * installmentPayment,
            positionExists: true
        });
    }

    function testRepayAtMaturityNoInstallmentsPaid(uint256 depositOne, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositOne, lenderOne);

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

        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, 0, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, totalPaymentCount, totalPaymentCount * installmentPayment, 0);
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: totalPaymentCount,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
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
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne - borrowAmount + totalPaymentCount * installmentPayment,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositOne - borrowAmount + totalPaymentCount * installmentPayment,
            positionExists: true
        });
    }

    function testRepayAtMaturitySomeInstallmentsAlreadyPaid(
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
        installmentLoanA.deposit(_5p, depositOne, lenderOne);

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

        // Repay
        skip(poolAConfigs.loanDuration - (timeSkipped / paymentPeriod));
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, 0, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, 0, 0);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            poolAConfigs.loanDuration / paymentPeriod,
            ((poolAConfigs.loanDuration / paymentPeriod) - (timeSkipped / paymentPeriod)) * installmentPayment,
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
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
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne -
                borrowAmount +
                (poolAConfigs.loanDuration / paymentPeriod) *
                installmentPayment,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositOne -
                borrowAmount +
                (poolAConfigs.loanDuration / paymentPeriod) *
                installmentPayment,
            positionExists: true
        });
    }

    function testLateRepayNoInstallmentsPaid(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(installmentLoanB), _5p);

        vm.prank(lenderOne, lenderOne);
        installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);

        (installmentPayment, earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        uint256 repaidAmount = (((installmentPayment - earnings) *
            (poolBConfigs.loanDuration / paymentPeriod) *
            1 hours) / SECONDS_PER_YEAR).mul(poolBConfigs.lateRepaymentFeeRate);

        // Repay
        skip(poolBConfigs.loanDuration + 1 hours);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, repaidAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, repaidAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PaymentMade(
            borrower,
            poolBConfigs.loanDuration / paymentPeriod,
            (poolBConfigs.loanDuration / paymentPeriod) * installmentPayment,
            (earnings * (poolBConfigs.loanDuration / paymentPeriod)).mul(_5p)
        );

        vm.prank(borrower, borrower);
        installmentLoanB.repay();

        instanceAddress = address(installmentLoanB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: repaidAmount,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount -
                borrowAmount +
                (poolBConfigs.loanDuration / paymentPeriod) *
                installmentPayment +
                repaidAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositAmount -
                borrowAmount +
                (poolBConfigs.loanDuration / paymentPeriod) *
                installmentPayment +
                repaidAmount,
            positionExists: true
        });
    }

    function testLateRepaySomeInstallmentsAlreadyPaid(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 timeSkipped
    ) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeSkipped = bound(
            timeSkipped,
            paymentPeriod,
            poolBConfigs.loanDuration - poolBConfigs.repaymentPeriodDuration - 1
        );
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(installmentLoanB), _5p);

        vm.prank(lenderOne, lenderOne);
        installmentLoanB.deposit(_5p, depositOne, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);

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
            (earnings * (timeSkipped / paymentPeriod)).mul(_5p)
        );
        vm.prank(borrower, borrower);
        installmentLoanB.makePaymentsDue();

        uint256 repaidAmount = (((installmentPayment - earnings) *
            ((poolBConfigs.loanDuration / paymentPeriod) - (timeSkipped / paymentPeriod)) *
            1 hours) / SECONDS_PER_YEAR).mul(poolBConfigs.lateRepaymentFeeRate);

        {
            uint256 expectedFees = (earnings *
                ((poolBConfigs.loanDuration / paymentPeriod) - (timeSkipped / paymentPeriod))).mul(_5p);
            // Repay
            skip(poolBConfigs.loanDuration - timeSkipped + 1 hours);
            vm.expectEmit(true, true, true, true);
            emit TickRepaid(_5p, repaidAmount, 0);
            vm.expectEmit(true, false, false, true);
            emit PrincipalRepaid(borrower, repaidAmount, 0);
            vm.expectEmit(true, false, false, true);
            emit PaymentMade(
                borrower,
                poolBConfigs.loanDuration / paymentPeriod,
                ((poolBConfigs.loanDuration / paymentPeriod) - (timeSkipped / paymentPeriod)) * installmentPayment,
                expectedFees
            );
            vm.prank(borrower, borrower);
            installmentLoanB.repay();

            instanceAddress = address(installmentLoanB);
            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
                expectedDeposits: depositOne,
                expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
                expectedTotalBorrowed: 0,
                expectedAccruals: 0
            });

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositOne,
                expectedBorrowedAmount: borrowAmount,
                expectedRepaidAmount: repaidAmount,
                expectedSinglePaymentAmount: installmentPayment,
                expectedSinglePaymentEarnings: earnings
            });
        }

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne -
                borrowAmount +
                (poolBConfigs.loanDuration / paymentPeriod) *
                installmentPayment +
                repaidAmount,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositOne -
                borrowAmount +
                (poolBConfigs.loanDuration / paymentPeriod) *
                installmentPayment +
                repaidAmount,
            positionExists: true
        });
    }

    function testNonStandardPhaseRepaymentRevert() public {
        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(installmentLoanA)
        );

        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, 5 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(5 ether, borrower);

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

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanA.repay();
    }
}
