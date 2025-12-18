// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';

/**
 * @notice IRolesManager
 * @author Atlendis Labs
 * @notice Roles Manager interface
 *         The Roles Manager is in charge of managing the various roles in the set of smart contracts of a product.
 *         The identified roles are
 *          - GOVERNANCE: allowed to manage the parameters of the contracts and various governance only actions,
 *          - BORROWER: allowed to perform borrow and repay actions,
 *          - OPERATOR: allowed to perform Position NFT or staked Position NFT transfer,
 *          - LENDER: allowed to deposit, update rate, withdraw etc...
 *          - MANAGER: allowed to deposit, update rate, withdraw etc. on behalf of a metapool
 */
interface IRolesManager is IERC165 {
    /**
     * @notice Cannot accept a governance role that was not proposed
     */
    error CANNOT_ACCEPT_GOVERNANCE_ROLE();

    /**
     * @notice Governance cannot remove itself the governance role
     */
    error GOVERNANCE_CANNOT_SELF_REVOKE();

    /**
     * @notice The target inputs are not permitted
     */
    error WRONG_INPUT();

    /**
     * @notice Propose the admin role to a target address
     */
    function proposeGovernanceRole(address account) external;

    /**
     * @notice Acceptation of an admin role that was previously proposed
     */
    function acceptGovernanceRole() external;

    /**
     * @notice Check if an address has a governance role
     * @param account Address to check
     * @return _ True if the address has a governance role, false otherwise
     */
    function isGovernance(address account) external view returns (bool);

    /**
     * @notice Check if an address has a borrower role
     * @param account Address to check
     * @return _ True if the address has a borrower role, false otherwise
     */
    function isBorrower(address account) external view returns (bool);

    /**
     * @notice Check if an address has a repayer role
     * @param account Address to check
     * @return _ True if the address has a repayer role, false otherwise
     */
    function isRepayer(address account) external view returns (bool);

    /**
     * @notice Check if an address has an operator role
     * @param account Address to check
     * @return _ True if the address has a operator role, false otherwise
     */
    function isOperator(address account) external view returns (bool);

    /**
     * @notice Check if an address has a lender role
     * @param account Address to check
     * @return _ True if the address has a lender role, false otherwise
     */
    function isLender(address account) external view returns (bool);

    /**
     * @notice Check if an address has product factory role
     * @param account Address to check
     * @return _ True if the address has a product factory role, false otherwise
     */
    function isProductFactory(address account) external view returns (bool);
}
