// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../../src/products/Loans/LoanBase/libraries/LoanTimelockLogic.sol';

contract BulletGovernanceTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletGovernanceTest contract');
        instanceAddress = address(bulletA);
    }

    /////////////////////////////
    /// Governance unit tests ///
    /////////////////////////////

    function testEnableOriginationByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        bulletA.enableOriginationPhase();
    }

    function testEnableOriginationPhaseNotPossible() public {
        vm.startPrank(governance);
        vm.expectRevert(LoanErrors.LOAN_BOOK_BUILDING_TIME_NOT_OVER.selector);
        bulletA.enableOriginationPhase();

        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletB.enableOriginationPhase();
    }

    function testEnableOriginationPhase() public {
        vm.startPrank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectEmit(true, false, false, false);
        emit OriginationPhaseEnabled(address(bulletA));
        bulletA.enableOriginationPhase();
        assertEq(uint256(LoanTypes.PoolPhase.ORIGINATION), uint256(bulletA.poolPhase()));
    }

    function testCancelLoanByNotGovernance() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        bulletA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleDuringOriginationPhase() public {
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletA.cancelLoan(true);
    }

    function testCancelLoanOnlyPossibleAfterOriginationPhaseExpired() public {
        vm.prank(governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();
        vm.prank(governance);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PERIOD_STILL_ACTIVE.selector);
        bulletA.cancelLoan(true);
    }

    function testCancelLoanRedistributeCancellationFeeWithDepositsHigherThenTargetOrigination(
        uint256 depositAmount
    ) public {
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
        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount) +
            depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = 0;

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(targetOriginationAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(bulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);

        instanceAddress = address(bulletB);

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

    function testCancelLoanRedistributeCancellationFeeWithDepositsLowerThenTargetOrigination(
        uint256 depositAmount
    ) public {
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

        instanceAddress = address(bulletB);

        uint256 expectedRepaidAmount = uint256(poolBConfigs.cancellationFeePc).mul(depositAmount) + depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        ) - uint256(poolBConfigs.cancellationFeePc).mul(depositAmount);

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositAmount));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(bulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);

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

    function testCancelLoanNotRedistributeCancellationFee(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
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

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount).div(depositAmount, ONE);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(bulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(false);

        instanceAddress = address(bulletB);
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
        bulletB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: 0,
            expectedAccruals: expectedRepaidAmount - depositAmount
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
        bulletB.enableBookBuildingPhase();

        vm.prank(lenderOne);
        positionId = bulletB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        uint256 expectedRepaidAmount = depositAmount;
        uint256 expectedAmountToWithdraw = depositAmount.mul(expectedRepaidAmount, ONE).div(depositAmount);
        uint256 expectedCancellationFeeEscrowRemaining = uint256(poolBConfigs.cancellationFeePc).mul(
            targetOriginationAmount
        );

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(bulletB), expectedCancellationFeeEscrowRemaining);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);

        instanceAddress = address(bulletB);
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
        bulletB.withdraw(positionId);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: 0,
            expectedTotalBorrowed: 0,
            expectedAccruals: expectedRepaidAmount - depositAmount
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
        bulletB.enableBookBuildingPhase();
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletB.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletB.deposit(_6p, depositTwo, lenderTwo);
        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletB.deposit(_7p, depositThree, lenderThree);

        // Enable origination phase
        vm.prank(governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        vm.prank(governance);
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_5p, uint256(poolBConfigs.cancellationFeePc).mul(depositOne));
        vm.expectEmit(false, false, false, true);
        emit CancelFeeDistributedInTick(_6p, uint256(poolBConfigs.cancellationFeePc).mul(depositTwo));
        vm.expectEmit(false, false, false, true);
        emit LoanOriginationCancelled(address(bulletB), 0 ether);
        skip(poolBConfigs.loanOriginationDuration + 1);
        bulletB.cancelLoan(true);

        instanceAddress = address(bulletB);
        uint256 expectedRepaidAmountTickOne = uint256(poolBConfigs.cancellationFeePc).mul(depositOne, ONE) + depositOne;
        uint256 expectedRepaidAmountTickTwo = uint256(poolBConfigs.cancellationFeePc).mul(depositTwo, ONE) + depositTwo;

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.CANCELLED,
            expectedDeposits: depositOne + depositThree + depositTwo,
            expectedTotalPaymentsCount: 0,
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
        bulletB.setFeesController(feesController);
    }

    function testSetFeesController() public {
        // Update Fees Controller
        CentralFeesController feesController = new CentralFeesController({rolesManager: rolesManagerA});

        bytes memory feesControllerConfig = abi.encode(0, 0, 0, 0, 0, 0, 0);
        vm.prank(governance, governance);
        feesController.initializePool(feesControllerConfig, address(bulletA));
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FeesControllerSet(address(feesController));
        bulletA.setFeesController(feesController);
        vm.stopPrank();

        ICentralFeesController poolFeeController = bulletA.FEES_CONTROLLER();
        assertEq(address(poolFeeController), address(feesController));
    }

    function testStartNonStandardProcedureNotGovernanceRevert(address randomRecipient) public {
        vm.startPrank(borrower, borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        bulletA.startNonStandardProcedure(randomRecipient, 0);
    }

    function testStartNonStandardProcedureDelayTooSmall(uint256 delay, address randomRecipient) public {
        delay = bound(delay, 0, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(bulletA.poolPhase()));

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectRevert(ITimelock.TIMELOCK_DELAY_TOO_SMALL.selector);
        bulletA.startNonStandardProcedure(randomRecipient, delay);
    }

    function testStartNonStandardProcedureSuccessf(uint256 delay, uint256 randomRecipient) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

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

        assertEq(uint256(LoanTypes.PoolPhase.ISSUED), uint256(bulletA.poolPhase()));

        uint256 timelockTimestamp = block.timestamp;

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit NonStandardProcedureStarted(address(uint160(randomRecipient)), delay);
        bulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);
        skip(delay);
        vm.expectEmit(true, true, true, true);
        emit TimelockExecuted(0);
        bulletA.executeTimelock();
        vm.stopPrank();

        LoanTimelock memory timelock = bulletA.getTimelock();
        assertEq(timelock.readyTimestamp, timelockTimestamp + delay);
        assertEq(timelock.recipient, address(uint160(randomRecipient)));
        assertEq(timelock.executedAt, block.timestamp);
        assertEq(uint256(LoanTypes.PoolPhase.NON_STANDARD), uint256(bulletA.poolPhase()));
    }

    function testExecuteInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        bulletA.executeTimelock();
    }

    function testExecuteNotReadyTimelock(address randomRecipient, uint256 delay, uint256 timeDelta) public {
        delay = bound(delay, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 1, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(governance, governance);
        bulletA.startNonStandardProcedure(randomRecipient, delay);

        skip(delay - timeDelta);

        vm.expectRevert(ITimelock.TIMELOCK_NOT_READY.selector);
        vm.prank(governance);
        bulletA.executeTimelock();
    }

    function testExecuteAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        bulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        bulletA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance);
        bulletA.executeTimelock();
    }

    function testCancelInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        bulletA.cancelTimelock();
    }

    function testCancelAlreadyExecutedTimelock(uint256 randomRecipient, uint256 delay) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        bulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        skip(delay);

        vm.prank(governance);
        bulletA.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance, governance);
        bulletA.cancelTimelock();
    }

    function testCancelTimelockSuccessful(uint256 randomRecipient, uint256 delay, uint256 timeDelta) public {
        randomRecipient = bound(randomRecipient, 1, HUNDRED_BILLION);
        delay = bound(delay, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY(), HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 0, bulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() - 1);
        vm.prank(lenderOne, lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance, governance);
        bulletA.startNonStandardProcedure(address(uint160(randomRecipient)), delay);

        vm.expectEmit(true, true, true, true);
        emit TimelockCancelled();
        vm.prank(governance, governance);
        bulletA.cancelTimelock();

        LoanTimelock memory timelock = bulletA.getTimelock();
        assertEq(timelock.readyTimestamp, 0);
        assertEq(timelock.recipient, address(0));
        assertEq(timelock.executedAt, 0);
    }

    function testUpdateMinDepositAmount(uint256 newMinDepositAmount) public {
        newMinDepositAmount = bound(newMinDepositAmount, 0, HUNDRED_BILLION);

        vm.expectEmit(true, true, true, true);
        emit MinDepositAmountUpdated(newMinDepositAmount);
        vm.prank(governance);
        bulletA.updateMinDepositAmount(newMinDepositAmount);

        assertEq(bulletA.minDepositAmount(), newMinDepositAmount);
    }

    function testToggleEarlyRepayToEnabled() public {
        assert(!bulletA.earlyRepayEnabled());
        vm.expectEmit(true, true, true, true);
        emit EarlyRepayEnabled(true);
        vm.prank(governance);
        bulletA.toggleEarlyRepayEnabled();
        assert(bulletA.earlyRepayEnabled());
    }

    function testToggleEarlyRepayToDisabled() public {
        vm.prank(governance);
        bulletA.toggleEarlyRepayEnabled();
        assert(bulletA.earlyRepayEnabled());
        vm.expectEmit(true, true, true, true);
        emit EarlyRepayEnabled(false);
        vm.prank(governance);
        bulletA.toggleEarlyRepayEnabled();
        assert(!bulletA.earlyRepayEnabled());
    }

    function testToggleEarlyRepayNotGovernanceRevert() public {
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        bulletA.toggleEarlyRepayEnabled();
    }
}
