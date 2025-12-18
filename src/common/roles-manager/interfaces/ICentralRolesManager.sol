// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IRolesManager.sol';

/**
 * @notice ICentralRolesManager
 * @author Atlendis Labs
 * @notice The Central Roles Manager is in charge of managing the various roles for several pools,
 * as opposed to the Standard Roles Manager which is in charge of managing the various roles for a single pool.
 * For this purpose, Central Roles Manager roles can be put into several categories:
 *  - Global roles: roles that are valid for all pools - GOVERNANCE, LENDER_ALLOWER
 *  - Pool specific roles: roles that are only valid for a specific pool - BORROWER, REPAYER, MANAGER
 *  - Roles that can be both: roles that can be toggled to be either of two last categories - OPERATOR, LENDER
 * This contract is an extension of the Roles Manager interface, and adds functionality to manage the pool specific roles.
 */
interface ICentralRolesManager is IRolesManager {
    /**
     * @notice Emitted when contract is linked to a pool instance
     * @param linkedContract Contract to be linked to pool
     * @param pool Unique identifier of the pool
     */
    event LinkedContractToPool(address linkedContract, string pool);

    /**
     * @notice Emitted when lenders are chosen on a pool basis rather than on a global basis
     * @param restrictionsEnabled True if lender role is specific to pool, false otherwise
     * @param pool Unique identifier of the pool
     */
    event PoolSpecificLenderToggled(bool restrictionsEnabled, string pool);

    /**
     * @notice Emitted when operators are chosen on a pool basis rather than on a global basis
     * @param restrictionsEnabled True if operator role is specific to pool, false otherwise
     * @param pool Unique identifier of the pool
     */
    event PoolSpecificOperatorToggled(bool restrictionsEnabled, string pool);

    /**
     * @notice Emitted when the restrictions on lenders is toggled
     * @param restrictionsEnabled True if restrictions are enabled, false otherwise
     * @param pool Unique identifier of the pool
     */
    event RestrictionsToggledForPool(bool restrictionsEnabled, string pool);

    /**
     * @notice Check if an address has a lender allower role
     * @param account Address to check
     * @return _ True if the address has a lender allower role, false otherwise
     */
    function isLenderAllower(address account) external view returns (bool);

    /**
     * @notice Check if an address has a borrower role
     * @param account Address to check
     * @param pool Pool id to check the account against
     * @return _ True if the address has a borrower role, false otherwise
     */
    function isBorrower(address account, string memory pool) external view returns (bool);

    /**
     * @notice Check if an address has a repayer role
     * @param account Address to check
     * @param pool Pool id to check the account against
     * @return _ True if the address has a repayer role, false otherwise
     */
    function isRepayer(address account, string memory pool) external view returns (bool);

    /**
     * @notice Check if an address has a manager role
     * @param account Address to check
     * @return _ True if the address has a manager role, false otherwise
     */
    function isManager(address account) external view returns (bool);

    /**
     * @notice Check if an address has a manager role
     * @param account Address to check
     * @param pool Pool id to check the account against
     * @return _ True if the address has a manager role, false otherwise
     */
    function isManager(address account, string memory pool) external view returns (bool);

    /**
     * @notice Check if an address has an operator role
     * @param account Address to check
     * @param pool Pool id to check the account against
     * @return _ True if the address has an operator role, false otherwise
     */
    function isOperator(address account, string memory pool) external view returns (bool);

    /**
     * @notice Check if an address has a lender role
     * @param account Address to check
     * @param pool Pool id to check the account against
     * @return _ True if the address has a lender role, false otherwise
     */
    function isLender(address account, string memory pool) external view returns (bool);

    /**
     * @notice Link a contract address to a pool instance
     * @param linkedContract Address of the contract to link
     * @param pool Pool id to link the contract to
     *
     * Emits a {LinkedContractToPool} event
     */
    function linkContractToPool(address linkedContract, string memory pool) external;

    /**
     * @notice Toggle pool specific lender management for the target pool
     * @param pool Pool id to toggle the restrictions for
     *
     * Emits a {PoolSpecificLenderToggled} event
     */
    function togglePoolSpecificLender(string memory pool) external;

    /**
     * @notice Toggle pool specific operator management for the target pool
     * @param pool Pool id to toggle the restrictions for
     *
     * Emits a {PoolSpecificOperatorToggled} event
     */
    function togglePoolSpecificOperator(string memory pool) external;

    /**
     * @notice Toggle the restrictions on lenders
     * @param pool Pool id to toggle the restrictions for
     *
     * Emits a {RestrictionsToggledForPool} event
     */
    function toggleRestrictionsForPool(string memory pool) external;
}
