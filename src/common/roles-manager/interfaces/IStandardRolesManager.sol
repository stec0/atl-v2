// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IRolesManager.sol';

/**
 * @notice IStandardRolesManager
 * @author Atlendis Labs
 * @notice Standard Roles Manager interface
 *         Extension of the RolesManager interface
 *         The restrictions on lenders can be toggled
 */
interface IStandardRolesManager is IRolesManager {
    /**
     * @notice Emitted when the restrictions on lenders is toggled
     * @param restrictionsEnabled True if restrictions are enabled, false otherwise
     */
    event RestrictionsToggled(bool restrictionsEnabled);

    /**
     * @notice Removes governance role from the deployer
     */
    function revokeDeployer() external;

    /**
     * @notice Returns a boolean stating whether restrictions are enabled or not
     */
    function lenderRestrictionsEnabled() external returns (bool);

    /**
     * @notice Toggle the restrictions on lenders
     *
     * Emits a {RestrictionsToggled} event
     */
    function toggleRestrictions() external;
}
