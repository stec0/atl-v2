// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLGovernanceTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    ManagedNonStandardRepaymentModule nonStandardRepaymentModule;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'RevolvingCreditLineGovernanceTest Contract');

        FreeERC20 token = new FreeERC20();
        PoolCustodian custodian = new PoolCustodian(rolesManager, token);
        vm.mockCall(
            address(revolvingCreditLineInstance),
            abi.encodeWithSelector(IPool.CUSTODIAN.selector),
            abi.encode(custodian)
        );
    }

    function testTogglePoolNotGovernanceRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.togglePool();
    }

    function testTogglePoolNonStandardRevert() public {
        setPhase(DataTypes.PoolPhase.NON_STANDARD);
        vm.prank(governance, governance);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.togglePool();
    }

    function testClosePoolSuccess() public {
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.OPEN));
        vm.expectEmit(true, true, true, true);
        emit Closed();
        vm.prank(governance, governance);
        revolvingCreditLineInstance.togglePool();
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.CLOSED));
    }

    function testOpenPoolSuccess() public {
        setPhase(DataTypes.PoolPhase.CLOSED);
        vm.expectEmit(true, true, true, true);
        emit Opened();
        vm.prank(governance, governance);
        revolvingCreditLineInstance.togglePool();
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.OPEN));
    }

    function testRescueProcedureSuccess() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        uint256 timelockTimestamp = block.timestamp;

        // Start rescue procedure
        uint256 delay = 30 days;
        address randomRecipient = address(34827498237498237423);
        vm.expectEmit(true, true, true, true);
        emit NonStandardProcedureStarted(randomRecipient, delay);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);

        RclTimelock memory timelock = revolvingCreditLineInstance.getTimelock();
        assertEq(timelock.readyTimestamp, timelockTimestamp + 30 days);
        assertEq(timelock.recipient, randomRecipient);
        assertEq(timelock.executedAt, 0);
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.CLOSED));

        skip(delay);

        // Execute timelock
        vm.expectEmit(true, true, true, true);
        emit TimelockExecuted(minDepositAmount);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.executeTimelock();

        timelock = revolvingCreditLineInstance.getTimelock();
        assertEq(timelock.readyTimestamp, timelockTimestamp + 30 days);
        assertEq(timelock.recipient, randomRecipient);
        assertEq(timelock.executedAt, block.timestamp);

        (, , uint256 nonStandardProcedureTimestamp, , , , ) = revolvingCreditLineInstance.currentLoan();
        assertTrue(nonStandardProcedureTimestamp == block.timestamp);
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.NON_STANDARD));
    }

    function teststartNonStandardProcedureWithDelayTooSmall() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        // Start rescue procedure
        address randomRecipient = address(34827498237498237423);
        uint256 delay = 1 days;
        vm.expectRevert(ITimelock.TIMELOCK_DELAY_TOO_SMALL.selector);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);
    }

    function testExecuteInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.executeTimelock();
    }

    function testExecuteNotReadyTimelock() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        address randomRecipient = address(34827498237498237423);
        uint256 delay = 30 days;

        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);

        skip(29 days);

        vm.expectRevert(ITimelock.TIMELOCK_NOT_READY.selector);
        vm.prank(governance);
        revolvingCreditLineInstance.executeTimelock();
    }

    function testExecuteAlreadyExecutedTimelock() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        address randomRecipient = address(34827498237498237423);
        uint256 delay = 30 days;

        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);

        skip(30 days);

        vm.prank(governance);
        revolvingCreditLineInstance.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance);
        revolvingCreditLineInstance.executeTimelock();
    }

    function testCancelInexistantTimelock() public {
        vm.expectRevert(ITimelock.TIMELOCK_INEXISTANT.selector);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.cancelTimelock();
    }

    function testCancelAlreadyExecutedTimelock() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        address randomRecipient = address(34827498237498237423);
        uint256 delay = 30 days;

        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);

        skip(30 days);

        vm.prank(governance);
        revolvingCreditLineInstance.executeTimelock();

        vm.expectRevert(ITimelock.TIMELOCK_ALREADY_EXECUTED.selector);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.cancelTimelock();
    }

    function testCancelTimelockSuccessful() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_15p, minDepositAmount, lenderOne);

        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.OPEN));

        address randomRecipient = address(34827498237498237423);
        uint256 delay = 30 days;

        vm.prank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(randomRecipient, delay);

        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.CLOSED));

        vm.expectEmit(true, true, true, true);
        emit TimelockCancelled();
        vm.prank(governance, governance);
        revolvingCreditLineInstance.cancelTimelock();

        RclTimelock memory timelock = revolvingCreditLineInstance.getTimelock();
        assertEq(timelock.readyTimestamp, 0);
        assertEq(timelock.recipient, address(0));
        assertEq(timelock.executedAt, 0);
        assertEq(uint256(revolvingCreditLineInstance.poolPhase()), uint256(DataTypes.PoolPhase.CLOSED));
    }

    function testSetZeroMinDepositAmountRevert() public {
        vm.prank(governance);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_WRONG_INPUT.selector);
        revolvingCreditLineInstance.setMinDepositAmount(0);
    }

    function testSetMinDepositAmount() public {
        uint256 newMinDepositAmount = 10 * ONE;

        vm.expectEmit(true, true, true, true);
        emit MinDepositAmountSet(newMinDepositAmount);
        vm.prank(governance);
        revolvingCreditLineInstance.setMinDepositAmount(newMinDepositAmount);

        assertEq(revolvingCreditLineInstance.minDepositAmount(), newMinDepositAmount);
    }

    function testSetMaxBorrowableAmount() public {
        uint256 maxBorrowableAmount = revolvingCreditLineInstance.maxBorrowableAmount();
        uint256 newMaxBorrowableAmount = maxBorrowableAmount + 10 * ONE;

        vm.expectEmit(true, true, true, true);
        emit MaxBorrowableAmountSet(newMaxBorrowableAmount);
        vm.prank(governance);
        revolvingCreditLineInstance.setMaxBorrowableAmount(newMaxBorrowableAmount);

        assertEq(revolvingCreditLineInstance.maxBorrowableAmount(), newMaxBorrowableAmount);
    }

    function testUpdateRolesManagerNotGovernanceRevert() public {
        address newRolesManager = address(1);

        vm.prank(borrower);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.updateRolesManager(newRolesManager);
    }

    function testUpdateRolesManager() public {
        address newRolesManager = address(1);
        vm.mockCall(newRolesManager, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(true));

        vm.expectEmit(true, true, true, true);
        emit RolesManagerUpdated(newRolesManager);
        vm.prank(governance);
        revolvingCreditLineInstance.updateRolesManager(newRolesManager);

        assertEq(address(revolvingCreditLineInstance.getRolesManager()), newRolesManager);
    }

    function testUpdateRolesWrongAddressRevert() public {
        address wrongAddress = address(1);
        vm.mockCall(wrongAddress, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(false));

        vm.prank(governance);
        vm.expectRevert(IManaged.WRONG_INPUT.selector);
        revolvingCreditLineInstance.updateRolesManager(wrongAddress);
    }

    function testSetFreezePeriodNotGovernanceRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.setFreezePeriod(loanDuration / 2);
    }

    function testSetFreezePeriodOverLoanDurationRevert() public {
        vm.prank(governance, governance);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_WRONG_INPUT.selector);
        revolvingCreditLineInstance.setFreezePeriod(2 * loanDuration);
    }

    function testSetRolloverTooCloseToRepayRevert(uint256 freezePeriod) public {
        freezePeriod = bound(freezePeriod, loanDuration / 2 - 1 days + 1, loanDuration / 2);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(loanDuration / 2);
        vm.prank(governance, governance);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_WRONG_INPUT.selector);
        revolvingCreditLineInstance.setFreezePeriod(freezePeriod);
    }

    function testSetRolloverAfterMaturityDefaultToZero() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(2 * loanDuration);

        vm.prank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FreezePeriodSet(0);
        revolvingCreditLineInstance.setFreezePeriod(loanDuration / 2);

        assertEq(revolvingCreditLineInstance.freezePeriod(), 0);
    }

    function testSetRolloverSuccess() public {
        assertEq(revolvingCreditLineInstance.freezePeriod(), 0);

        vm.prank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FreezePeriodSet(loanDuration / 2);
        revolvingCreditLineInstance.setFreezePeriod(loanDuration / 2);

        assertEq(revolvingCreditLineInstance.freezePeriod(), loanDuration / 2);
    }

    function testSetFeesControllerAddress() public {
        CentralFeesController otherFeesController = new CentralFeesController(rolesManager);

        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );
        vm.prank(governance, governance);
        otherFeesController.initializePool(feesControllerConfig, address(revolvingCreditLineInstance));

        // Test
        vm.startPrank(governance, governance);
        vm.expectEmit(true, true, true, true);
        emit FeesControllerSet(address(otherFeesController));
        revolvingCreditLineInstance.setFeesController(otherFeesController);
        vm.stopPrank();

        assertTrue(address(revolvingCreditLineInstance.FEES_CONTROLLER()) == address(otherFeesController));
    }

    function testWithdrawalFeesNotGovernanceRevert() public {
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.withdrawFees();
    }

    function testToggleRolloverlNotGovernanceRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.toggleRolloverEnabled();
    }

    function testToggleRolloverSuccess() public {
        assertFalse(revolvingCreditLineInstance.rolloverActive());
        vm.expectEmit(true, true, true, true);
        emit RolloverEnabled(true);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        assertTrue(revolvingCreditLineInstance.rolloverActive());
    }

    function testToggleEarlyRepayNotGovernanceRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
    }

    function testToggleEarlyRepaySuccess() public {
        assertFalse(revolvingCreditLineInstance.earlyRepayActive());
        vm.expectEmit(true, true, true, true);
        emit EarlyRepayEnabled(true);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
        assertTrue(revolvingCreditLineInstance.earlyRepayActive());
    }

    function testToggleExitNotGovernanceRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.toggleExitEnabled();
    }

    function testToggleExitSuccess() public {
        assertTrue(revolvingCreditLineInstance.exitActive());
        vm.expectEmit(true, true, true, true);
        emit ExitEnabled(false); // exit is toggled in setup
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleExitEnabled();
        assertFalse(revolvingCreditLineInstance.exitActive());
    }
}
