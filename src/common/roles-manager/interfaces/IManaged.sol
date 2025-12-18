// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IRolesManager.sol';

/**
 * @title IManaged
 * @author Atlendis Labs
 * @notice Interface in order to integrate roles and permissions managed by a RolesManager
 */
interface IManaged {
    /**
     * @notice Thrown when the input contract does not support the right interface id
     */
    error WRONG_INPUT();

    /**
     * @notice Thrown when a zero address is set as input
     */
    error ZERO_ADDRESS_NOT_ALLOWED();

    /**
     * @notice Thrown when sender is not a governance address
     */
    error ONLY_GOVERNANCE();

    /**
     * @notice Emitted when the Roles Manager contract has been updated
     * @param rolesManager New Roles Manager contract address
     */
    event RolesManagerUpdated(address indexed rolesManager);

    /**
     * @notice Update the Roles Manager contract
     * @param rolesManager The new Roles Manager contract
     *
     * Emits a {RolesManagerUpdated} event
     */
    function updateRolesManager(address rolesManager) external;

    /**
     * @notice Retrieve the Roles Manager contract
     * @return rolesManager The Roles Manager contract
     */
    function getRolesManager() external view returns (IRolesManager rolesManager);
}
