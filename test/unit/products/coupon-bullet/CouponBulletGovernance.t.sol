// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTimelockLogic.sol';

contract CouponBulletGovernanceTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletGovernanceTest contract');
        instanceAddress = address(couponBulletA);
    }

    /////////////////////////////
    /// Governance unit tests ///
    /////////////////////////////

    function testEnableOriginationByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        couponBulletA.enableOriginationPhase();
    }

    function testEnableOriginationPhaseNotPossible() public {
        vm.startPrank(governance);
        vm.expectRevert(LoanErrors.LOAN_BOOK_BUILDING_TIME_NOT_OVER.selector);
        couponBulletA.enableOriginationPhase();

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletB.enableOriginationPhase();
    }

    function testEnableOriginationPhase() public {
        vm.startPrank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectEmit(true, false, false, false);
        emit OriginationPhaseEnabled(address(couponBulletA));
        couponBulletA.enableOriginationPhase();
        assertEq(uint256(LoanTypes.PoolPhase.ORIGINATION), uint256(couponBulletA.poolPhase()));
    }

    function testCancelLoanByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        couponBulletA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleDuringOriginationPhase() public {
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleAfterOriginationPhaseExpired() public {
        vm.prank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PERIOD_STILL_ACTIVE.selector);
        couponBulletA.cancelLoan(true);
    }

    function testCancelLoanRedistributeCancellationFeeWithDepositsHigherThenTargetOrigination(
        uint256 depositAmount
    ) public {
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
        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount) +
            depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = 0;

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(couponBulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);

        instanceAddress = address(couponBulletB);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedAmountToWithdraw,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmount,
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
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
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

    function testCancelLoanRedistributeCancellationFeeWithDepositsLowerThenTargetOrigination(
        uint256 depositAmount
    ) public {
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

        instanceAddress = address(couponBulletB);

        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        ) - uint256(poolBConfigs.cancellationFeePc).mul(depositAmount);

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(couponBulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedAmountToWithdraw,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmount,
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
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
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

    function testCancelLoanNotRedistributeCancellationFee(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerB.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = couponBulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount, ONE);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(couponBulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(false);

        instanceAddress = address(couponBulletB);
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

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        vm.roll(block.number + 1);
        emit Withdrawn(0, lenderOne, expectedAmountToWithdraw);
        couponBulletB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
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

    function testCancelLoanMinimumOriginationNotReached(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, minOriginationAmount - 1);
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

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(couponBulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);

        instanceAddress = address(couponBulletB);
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

        vm.prank(lenderOne);
        vm.expectEmit(true, true, false, true);
        vm.roll(block.number + 1);
        emit Withdrawn(0, lenderOne, expectedAmountToWithdraw);
        couponBulletB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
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

    function testCancelLoanDepositsMoreThanTargetAmountRedistributeCancellationFee(
        uint256 depositOne,
        uint256 depositThree
    ) public {
        depositOne = bound(depositOne, minDepositAmount, 9 * ONE);
        depositThree = bound(depositThree, minDepositAmount, HUNDRED_BILLION);
        uint256 depositTwo = minDepositAmount + 9 * ONE - depositOne;

        // Permissions
        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);
        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletB.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletB.deposit(_6p, depositTwo, lenderTwo);
        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = couponBulletB.deposit(_7p, depositThree, lenderThree);

        // Enable origination phase
        vm.prank(governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        vm.prank(governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositOne));
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_6p, uint256(poolBConfigs.cancellationFeePc).mul(depositTwo));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(couponBulletB), 0 ether);
        skip(poolBConfigs.loanOriginationDuration + 1);
        couponBulletB.cancelLoan(true);

        instanceAddress = address(couponBulletB);
        uint256 expectedRepaidAmountTickOne = uint256(poolBConfigs.cancellationFeePc).mul(depositOne, ONE) + depositOne;
        uint256 expectedRepaidAmountTickTwo = uint256(poolBConfigs.cancellationFeePc).mul(depositTwo, ONE) + depositTwo;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositOne + depositThree + depositTwo,
            expectedTotalPaymentsCount: poolBConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: 0,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: expectedRepaidAmountTickOne,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _6p,
            expectedDepositedAmount: depositTwo,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: expectedRepaidAmountTickTwo,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });
        assertTickState({
            rate: _7p,
            expectedDepositedAmount: depositThree,
            expectedBorrowedAmount: 0,
            expectedRepaidAmount: depositThree,
            expectedSinglePaymentAmount: 0,
            expectedSinglePaymentEarnings: 0
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmountTickOne,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmountTickOne,
            positionExists: true
        });
        positionId = positionTwo;
        assertPositionState({
            expectedDepositedAmount: depositTwo,
            expectedRate: _6p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: expectedRepaidAmountTickTwo,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: expectedRepaidAmountTickTwo,
            positionExists: true
        });
        positionId = positionThree;
        assertPositionState({
            expectedDepositedAmount: depositThree,
            expectedRate: _7p,
            expectedDepositBlockNumber: block.number,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositThree,
            expectedRepartitionBorrowedAmount: 0,
            expectedRepartitionWithdrawable: depositThree,
            positionExists: true
        });
    }

    function testSetFeesControllerWrongPhase() public {
        // Update Fees Controller
        CentralFeesController feesController = new CentralFeesController({rolesManager: rolesManagerB});
        vm.prank(governance, governance);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletB.setFeesController(feesController);
    }

    function testSetFeesController() public {
        // Update Fees Controller
        CentralFeesController feesController = new CentralFeesController({rolesManager: rolesManagerA});

        bytes memory feesControllerConfig = abi.encode(0, 0, 0, 0, 0, 0, 0);
        vm.prank(governance, governance);

        feesController.initializePool(feesControllerConfig, address(couponBulletA));
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FeesControllerSet(address(feesController));
        couponBulletA.setFeesController(feesController);
        vm.stopPrank();

        ICentralFeesController poolFeeController = couponBulletA.FEES_CONTROLLER();
        assertEq(address(poolFeeController), address(feesController));
    }

    function testStartNonStandardProcedureNotGovernanceRevert(address randomRecipient) public {
        vm.startPrank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        couponBulletA.startNonStandardProcedure(randomRecipient, 0);
    }

    function testStartNonStandardProcedureDelayTooSmall(uint256 delay, address randomRecipient) public {
        delay = bound(delay, 0, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(couponBulletA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectRevert(ITimelock.TIMELOCK_DELAY_TOO_SMALL.selector);
        couponBulletA.startNonStandardProcedure(randomRecipient, delay);
    }

    function testStartNonStandardProcedureSuccess(uint256 delay, uint256 randomRecipient) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(couponBulletA.poolPhase()));

        uint256 timelockTimestamp = block.timestamp;

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit NonStandardProcedureStarted(address(uint160(randomRecipient)), delay);
        couponBulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);
        skip(delay);
        vm.expectEmit(true, true, true, true);
        emit TimelockExecuted(0);
        couponBulletA.executeTimelock();
        vm.stopPrank();

        LoanTimelock memory timelock = couponBulletA.getTimelock();
        assertEq(timelock.readyTimestamp, timelockTimestamp + delay);
        assertEq(timelock.recipient, address(uint160(randomRecipient)));
        assertEq(timelock.executedAt, block.timestamp);
        assertEq(uint256(LoanTypes.PoolPhase.NON_STANDARD), uint256(couponBulletA.poolPhase()));
    }

    function testExecuteInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        couponBulletA.executeTimelock();
    }

    function testExecuteNotReadyTimelock(address randomRecipient, uint256 delay, uint256 timeDelta) public {
        delay = bound(delay, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 1, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());

        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(governance, governance);
        couponBulletA.startNonStandardProcedure(randomRecipient, delay);

        skip(delay - timeDelta);

        vm.expectRevert(ITimelock.TIMELOCK_NOT_READY.selector);
        vm.prank(governance);
        couponBulletA.executeTimelock();
    }

    function testExecuteAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        couponBulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        couponBulletA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance);
        couponBulletA.executeTimelock();
    }

    function testCancelInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        couponBulletA.cancelTimelock();
    }

    function testCancelAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        couponBulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        couponBulletA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance, governance);
        couponBulletA.cancelTimelock();
    }

    function testCancelTimelockSuccessful(uint256 randomRecipient, uint256 delay, uint256 timeDelta) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 0, couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
        vm.prank(lenderOne, lenderOne);
        couponBulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        couponBulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        vm.expectEmit(true, true, true, true);
        emit TimelockCancelled();
        vm.prank(governance, governance);
        couponBulletA.cancelTimelock();

        LoanTimelock memory timelock = couponBulletA.getTimelock();
        assertEq(timelock.readyTimestamp, 0);
        assertEq(timelock.recipient, address(0));
        assertEq(timelock.executedAt, 0);
    }

    function testUpdateMinDepositAmount() public {
        uint256 newMinDepositAmount = 10 * ONE;

        vm.expectEmit(true, true, true, true);
        emit MinDepositAmountUpdated(newMinDepositAmount);
        vm.prank(governance);
        couponBulletA.updateMinDepositAmount(newMinDepositAmount);

        assertEq(couponBulletA.minDepositAmount(), newMinDepositAmount);
    }
}
