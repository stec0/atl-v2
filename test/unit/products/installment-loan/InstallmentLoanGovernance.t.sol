// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract InstallmentLoanGovernanceTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanGovernanceTest contract');
        instanceAddress = address(installmentLoanA);
    }

    /////////////////////////////
    /// Governance unit tests ///
    /////////////////////////////

    function testEnableOriginationByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        installmentLoanA.enableOriginationPhase();
    }

    function testEnableOriginationPhaseNotPossible() public {
        vm.startPrank(governance);
        vm.expectRevert(LoanErrors.LOAN_BOOK_BUILDING_TIME_NOT_OVER.selector);
        installmentLoanA.enableOriginationPhase();

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanB.enableOriginationPhase();
    }

    function testEnableOriginationPhase() public {
        vm.startPrank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectEmit(true, false, false, false);
        emit OriginationPhaseEnabled(address(installmentLoanA));
        installmentLoanA.enableOriginationPhase();
        assertEq(uint256(LoanTypes.PoolPhase.ORIGINATION), uint256(installmentLoanA.poolPhase()));
    }

    function testCancelLoanByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        installmentLoanA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleDuringOriginationPhase() public {
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleAfterOriginationPhaseExpired() public {
        vm.prank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PERIOD_STILL_ACTIVE.selector);
        installmentLoanA.cancelLoan(true);
    }

    function testCancelLoanRedistributeCancellationFeeWithDepositsHigherThenTargetOrigination(
        uint256 depositAmount
    ) public {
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
        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount) +
            depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = 0;

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(installmentLoanB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);

        instanceAddress = address(installmentLoanB);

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
        installmentLoanB.withdraw(positionId);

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
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        instanceAddress = address(installmentLoanB);

        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(10 * ONE) -
            uint256(poolBConfigs.cancellationFeePc).mul(depositAmount);

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(installmentLoanB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);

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
        installmentLoanB.withdraw(positionId);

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
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount, ONE);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(installmentLoanB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(false);

        instanceAddress = address(installmentLoanB);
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
        installmentLoanB.withdraw(positionId);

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
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(installmentLoanB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);

        instanceAddress = address(installmentLoanB);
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
        installmentLoanB.withdraw(positionId);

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

        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanB.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanB.deposit(_6p, depositTwo, lenderTwo);
        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanB.deposit(_7p, depositThree, lenderThree);

        // Enable origination phase
        vm.prank(governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        vm.prank(governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositOne));
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_6p, uint256(poolBConfigs.cancellationFeePc).mul(depositTwo));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(installmentLoanB), 0 ether);
        skip(poolBConfigs.loanOriginationDuration + 1);
        installmentLoanB.cancelLoan(true);

        instanceAddress = address(installmentLoanB);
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
        installmentLoanB.setFeesController(feesController);
    }

    function testSetFeesController() public {
        // Update Fees Controller
        CentralFeesController feesController = new CentralFeesController({rolesManager: rolesManagerA});

        bytes memory feesControllerConfig = abi.encode(0, 0, 0, 0, 0, 0, 0);
        vm.prank(governance, governance);

        feesController.initializePool(feesControllerConfig, address(installmentLoanA));

        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FeesControllerSet(address(feesController));
        installmentLoanA.setFeesController(feesController);
        vm.stopPrank();

        ICentralFeesController poolFeeController = installmentLoanA.FEES_CONTROLLER();
        assertEq(address(poolFeeController), address(feesController));
    }

    function testStartNonStandardProcedureNotGovernanceRevert(address randomRecipient) public {
        vm.startPrank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        installmentLoanA.startNonStandardProcedure(randomRecipient, 0);
    }

    function testStartNonStandardProcedureDelayTooSmall(uint256 delay, address randomRecipient) public {
        delay = bound(delay, 0, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(installmentLoanA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectRevert(ITimelock.TIMELOCK_DELAY_TOO_SMALL.selector);
        installmentLoanA.startNonStandardProcedure(randomRecipient, delay);
    }

    function testStartNonStandardProcedureSuccess(uint256 delay, uint256 randomRecipient) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(installmentLoanA.poolPhase()));

        uint256 timelockTimestamp = block.timestamp;

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit NonStandardProcedureStarted(address(uint160(randomRecipient)), delay);
        installmentLoanA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);
        skip(delay);
        vm.expectEmit(true, true, true, true);
        emit TimelockExecuted(0);
        installmentLoanA.executeTimelock();
        vm.stopPrank();

        LoanTimelock memory timelock = installmentLoanA.getTimelock();
        assertEq(timelock.readyTimestamp, timelockTimestamp + delay);
        assertEq(timelock.recipient, address(uint160(randomRecipient)));
        assertEq(timelock.executedAt, block.timestamp);
        assertEq(uint256(LoanTypes.PoolPhase.NON_STANDARD), uint256(installmentLoanA.poolPhase()));
    }

    function testExecuteInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        installmentLoanA.executeTimelock();
    }

    function testExecuteNotReadyTimelock(address randomRecipient, uint256 delay, uint256 timeDelta) public {
        delay = bound(delay, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 1, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY());

        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(governance, governance);
        installmentLoanA.startNonStandardProcedure(randomRecipient, delay);

        skip(delay - timeDelta);

        vm.expectRevert(ITimelock.TIMELOCK_NOT_READY.selector);
        vm.prank(governance);
        installmentLoanA.executeTimelock();
    }

    function testExecuteAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        installmentLoanA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        installmentLoanA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance);
        installmentLoanA.executeTimelock();
    }

    function testCancelInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        installmentLoanA.cancelTimelock();
    }

    function testCancelAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        installmentLoanA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        installmentLoanA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance, governance);
        installmentLoanA.cancelTimelock();
    }

    function testCancelTimelockSuccessful(uint256 randomRecipient, uint256 delay, uint256 timeDelta) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 0, installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        installmentLoanA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        vm.expectEmit(true, true, true, true);
        emit TimelockCancelled();
        vm.prank(governance, governance);
        installmentLoanA.cancelTimelock();

        LoanTimelock memory timelock = installmentLoanA.getTimelock();
        assertEq(timelock.readyTimestamp, 0);
        assertEq(timelock.recipient, address(0));
        assertEq(timelock.executedAt, 0);
    }

    function testUpdateMinDepositAmount() public {
        uint256 newMinDepositAmount = 10 * ONE;

        vm.expectEmit(true, true, true, true);
        emit MinDepositAmountUpdated(newMinDepositAmount);
        vm.prank(governance);
        installmentLoanA.updateMinDepositAmount(newMinDepositAmount);

        assertEq(installmentLoanA.minDepositAmount(), newMinDepositAmount);
    }
}
