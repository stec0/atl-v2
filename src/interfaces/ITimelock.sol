// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title ITimelock
 * @author Atlendis Labs
 * @notice Interface of a basic Timelock
 *         Timelocks are considered for non standard repay and rescue procedures
 *         Initiation of such procedures are not specified here
 */
interface ITimelock {
    /**
     * @notice Thrown when trying to interact with inexistant timelock
     */
    error TIMELOCK_INEXISTANT();

    /**
     * @notice Thrown when trying to interact with an already executed timelock
     */
    error TIMELOCK_ALREADY_EXECUTED();

    /**
     * @notice Thrown when trying to interact with an already executed timelock
     */
    error TIMELOCK_NOT_READY();

    /**
     * @notice Thrown when trying to interact with an already initiated timelock
     */
    error TIMELOCK_ALREADY_INITIATED();

    /**
     * @notice Thrown when the input delay for a timelock is too small
     */
    error TIMELOCK_DELAY_TOO_SMALL();

    /**
     * @notice Emitted when a timelock has been cancelled
     */
    event TimelockCancelled();

    /**
     * @notice Emitted when a timelock has been executed
     * @param transferredAmount Amount of transferred tokens
     */
    event TimelockExecuted(uint256 transferredAmount);

    /**
     * @notice Execute a ready timelock
     *
     * Emits a {TimelockExecuted} event
     */
    function executeTimelock() external;

    /**
     * @notice Cancel a timelock
     *
     * Emits a {TimelockCancelled} event
     */
    function cancelTimelock() external;
}
