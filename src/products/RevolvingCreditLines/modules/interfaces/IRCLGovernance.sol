// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/fees/interfaces/IFeesController.sol';
import '../../../../common/non-standard-repayment/INonStandardRepaymentModule.sol';
import '../../../../interfaces/ITimelock.sol';
import '../../libraries/RclTimelockLogic.sol';

/**
 * @title IRCLGovernance
 * @author Atlendis Labs
 */
interface IRCLGovernance is ITimelock {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when the pool is closed
     */
    event Closed();

    /**
     * @notice Emitted when the pool is opened
     */
    event Opened();

    /**
     * @notice Emitted when the rolloverEnabled is toggled
     */
    event RolloverEnabled(bool rolloverEnabled);

    /**
     * @notice Emitted when the earlyRepayEnabled is toggled
     */
    event EarlyRepayEnabled(bool earlyRepayEnabled);

    /**
     * @notice Emitted when the exitEnabled is toggled
     */
    event ExitEnabled(bool exitEnabled);

    /**
     * @notice Emitted when fees are withdrawn to the fees controller
     * @param fees Amount of fees withdrawn to the fees controller
     */
    event FeesWithdrawn(uint256 fees);

    /**
     * @notice Emitted when the fees controller is set
     * @param feesController Address of the fees controller
     */
    event FeesControllerSet(address feesController);

    /**
     * @notice Emitted when the position descriptor is set
     * @param positionDescriptor Address of the position descriptor
     */
    event PositionDescriptorSet(address positionDescriptor);

    /**
     * @notice Emitted when the minimum deposit amount has been set
     * @param minDepositAmount Set value of the minimum deposit amount
     */
    event MinDepositAmountSet(uint256 minDepositAmount);

    /**
     * @notice Emitted when the maximum borrowable amount has been set
     * @param maxBorrowableAmount Updated value of the maximum borrowable amount
     */
    event MaxBorrowableAmountSet(uint256 maxBorrowableAmount);

    /**
     * @notice Emitted when the loan finalization period has been set
     * @param freezePeriod The amount of time before maturity during which no liquidity can be withdrawn
     */
    event FreezePeriodSet(uint256 freezePeriod);

    /**
     * @notice Emitted when a non standard repayment procedure has started
     * @param nonStandardRepaymentModule Address of the non standard repayment module contract
     * @param delay Timelock delay
     */
    event NonStandardRepaymentProcedureStarted(address nonStandardRepaymentModule, uint256 delay);

    /**
     * @notice Emitted when a non standard case mitigation procedure has started
     * @param recipient Recipient address of the unborrowed funds
     * @param delay Timelock delay
     */
    event NonStandardProcedureStarted(address recipient, uint256 delay);

    /*//////////////////////////////////////////////////////////////
                        POOL LIFECYCLE MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Closes and Opens the pool
     * If the pool is OPEN, changes the pool phase to CLOSED, stops all actions in the pool
     * If the pool is CLOSED, changes the pool phase to OPEN, opens up all actions in the pool again
     *
     * Emits a {Open} or {Closed} event
     */
    function togglePool() external;

    /**
     * @notice Toggles rollover feature
     * Emits a {RolloverEnabled} event
     */
    function toggleRolloverEnabled() external;

    /**
     * @notice Toggles early repayment feature
     * Emits a {EarlyRepayEnabled} event
     */
    function toggleEarlyRepayEnabled() external;

    /**
     * @notice Toggles exit feature
     * Emits a {ExitEnabled} event
     */
    function toggleExitEnabled() external;

    /**
     * @notice Withdraw fees to the fees controller
     *
     * Emits a {FeesWithdrawn} event
     */
    function withdrawFees() external;

    /*//////////////////////////////////////////////////////////////
                        POOL PARAMETERS MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Set the fees controller contract address
     * @param feesController Address of the fees controller
     *
     * Emits a {FeesControllerSet} event
     */
    function setFeesController(IFeesController feesController) external;

    /**
     * @notice Update the minimum deposit amount
     * @param minDepositAmount New value of the minimum deposit amount
     *
     * Emits a {MinDepositAmountSet} event
     */
    function setMinDepositAmount(uint256 minDepositAmount) external;

    /**
     * @notice Update the maximum borrowable amount
     * @param maxBorrowableAmount New value of the maximum borrowable amount
     *
     * Emits a {MaxBorrowableAmountSet} event
     */
    function setMaxBorrowableAmount(uint256 maxBorrowableAmount) external;

    /**
     * @notice Update the loan finalization period
     * @param freezePeriod New value of the loan finalization period
     *
     * Emits a {FreezePeriodSet} event
     */
    function setFreezePeriod(uint256 freezePeriod) external;

    /*//////////////////////////////////////////////////////////////
                        NON STANDARD PROCEDURES
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Retrieve the current timelock
     * @return timelock The current timelock, may be empty
     */
    function getTimelock() external view returns (RclTimelock memory timelock);

    /**
     * @notice Start a rescue procedure by initiating a timelock for
     * - Stops all native actions possible in the pool
     * @param recipient Address to which the funds will be sent
     * @param delay Timelock delay
     *
     * Emits a {NonStandardProcedureStarted} event
     */
    function startNonStandardProcedure(address recipient, uint256 delay) external;
}
