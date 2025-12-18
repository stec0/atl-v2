// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/custodian/PoolCustodian.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTypes.sol';

contract BulletBorrowersRepayTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletBorrowersRepayTest contract');
        instanceAddress = address(bulletA);
    }

    function testRepayBorrowerNotAllowed() public {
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
        bulletA.borrow(minDepositAmount, borrower);

        // Repay
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        bulletA.repay();
    }

    function testRepayNotAllowedBeforeMaturity() public {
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
        bulletA.borrow(minDepositAmount, borrower);

        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_REPAY_TOO_EARLY.selector);
        bulletA.repay();
    }

    function testEarlyRepay(uint256 depositOne, uint256 borrowAmount, uint256 timeDelta) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 0, poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration - 1);
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(governance, governance);
        bulletA.toggleEarlyRepayEnabled();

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
        skip(timeDelta);
        uint256 expectedRepayAmount = uint256(borrowAmount).div(TimeValue.getDiscountFactor(_5p, timeDelta, ONE), ONE);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedRepayAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, expectedRepayAmount, 0);
        vm.prank(borrower, borrower);
        bulletA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepayAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepayAmount + (depositOne - borrowAmount),
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepayAmount + (depositOne - borrowAmount),
            positionExists: true
        });
    }

    function testEarlyRepayRevert(uint256 depositOne, uint256 borrowAmount, uint256 timeDelta) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 0, poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration - 1);
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositOne, lenderOne);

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
        skip(timeDelta);
        vm.expectRevert(LoanErrors.LOAN_REPAY_TOO_EARLY.selector);
        vm.prank(borrower, borrower);
        bulletA.repay();
    }

    function testRepayRepaymentPeriod(uint256 depositOne, uint256 borrowAmount, uint256 timeDelta) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeDelta = bound(
            timeDelta,
            poolAConfigs.loanDuration - poolAConfigs.repaymentPeriodDuration / 2,
            poolAConfigs.loanDuration
        );
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositOne, lenderOne);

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
        skip(timeDelta);
        uint256 expectedRepayAmount = uint256(borrowAmount).div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE),
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedRepayAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, expectedRepayAmount, 0);
        vm.prank(borrower, borrower);
        bulletA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });
        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepayAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepayAmount + (depositOne - borrowAmount),
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepayAmount + (depositOne - borrowAmount),
            positionExists: true
        });
    }

    function testRepayAtMaturity(uint256 depositOne, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositOne, lenderOne);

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
        uint256 expectedRepayAmount = uint256(borrowAmount).div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE),
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedRepayAmount, 0);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, expectedRepayAmount, 0);
        vm.prank(borrower, borrower);
        bulletA.repay();

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepayAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepayAmount + (depositOne - borrowAmount),
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepayAmount + (depositOne - borrowAmount),
            positionExists: true
        });
    }

    function testLateRepay(uint256 depositOne, uint256 borrowAmount, uint256 timeDeltaIntoLateRepay) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, 1 days);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        vm.prank(lenderOne, lenderOne);
        bulletB.deposit(_5p, depositOne, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);

        // Repay
        skip(poolBConfigs.loanDuration + timeDeltaIntoLateRepay);
        uint256 expectedRepayAmountAtMaturity = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolBConfigs.loanDuration, ONE),
            ONE
        );
        uint256 expectedLateRepayAmount = expectedRepayAmountAtMaturity.div(
            TimeValue.getDiscountFactor(poolBConfigs.lateRepaymentFeeRate, timeDeltaIntoLateRepay, ONE),
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedLateRepayAmount, 0);
        vm.expectEmit(true, true, false, true);
        emit PrincipalRepaid(borrower, expectedLateRepayAmount, 0);
        vm.prank(borrower, borrower);
        bulletB.repay();

        instanceAddress = address(bulletB);
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedLateRepayAmount,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedLateRepayAmount + (depositOne - borrowAmount),
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedLateRepayAmount + (depositOne - borrowAmount),
            positionExists: true
        });
    }

    function testRepayWithInterestFees(uint256 depositOne, uint256 borrowAmount, uint256 interestRateFee) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositOne = bound(depositOne, borrowAmount, HUNDRED_BILLION);
        interestRateFee = bound(interestRateFee, 1, ONE - 1);
        // Setup Fee Collector
        vm.prank(governance, governance);
        feesController.setInterestFeesRate(address(bulletA), interestRateFee);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, depositOne, lenderOne);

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
        uint256 expectedRepayAmount = borrowAmount.div(
            TimeValue.getDiscountFactor(_5p, poolAConfigs.loanDuration, ONE),
            ONE
        );
        uint256 expectedFees = (expectedRepayAmount - borrowAmount).mul(interestRateFee, ONE);
        vm.expectEmit(true, true, true, true);
        emit TickRepaid(_5p, expectedRepayAmount - expectedFees, expectedFees);
        vm.expectEmit(true, false, false, true);
        emit PrincipalRepaid(borrower, expectedRepayAmount, expectedFees);
        vm.prank(borrower, borrower);
        bulletA.repay();
        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.REPAID,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: expectedRepayAmount - expectedFees,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        uint256 expectedCurrentValue = expectedRepayAmount + (depositOne - borrowAmount) - expectedFees;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedCurrentValue,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedCurrentValue,
            positionExists: true
        });
    }

    function testNonStandardPhaseRepaymentRevert() public {
        token = new FreeERC20();
        PoolCustodian custodian = new PoolCustodian(rolesManagerA, token);
        vm.mockCall(address(bulletA), abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(bulletA)
        );

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, 5 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(5 ether, borrower);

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

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletA.repay();
    }
}
