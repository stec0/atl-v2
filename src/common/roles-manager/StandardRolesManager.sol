// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/access/AccessControl.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/ERC165.sol';

import './interfaces/IStandardRolesManager.sol';

/**
 * @title StandardRolesManager
 * @author Atlendis Labs
 * @notice Implementation of the IStandardRolesManager
 *         The LENDER_ALLOWER_ROLE is introduced, it acts as a middleman between the DEFAULT_ADMIN_ROLE and the LENDER_ROLE
 */
contract StandardRolesManager is AccessControl, IStandardRolesManager {
    bytes32 public constant OPERATOR_ROLE = keccak256('OPERATOR_ROLE');
    bytes32 public constant LENDER_ROLE = keccak256('LENDER_ROLE');
    bytes32 public constant BORROWER_ROLE = keccak256('BORROWER_ROLE');
    bytes32 public constant REPAYER_ROLE = keccak256('REPAYER_ROLE');
    bytes32 public constant NOT_ALLOWED_LENDER_ROLE = keccak256('NOT_ALLOWED_LENDER_ROLE');
    bytes32 public constant LENDER_ALLOWER_ROLE = keccak256('LENDER_ALLOWER_ROLE');
    bytes32 public constant PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');

    address internal _deployer;
    bool internal _lenderRestrictionsEnabled;
    mapping(address => bool) public _pendingGovernanceRoles;

    /**
     * @dev Constructor
     * @param governance Address of the governance
     */
    constructor(address governance) {
        _deployer = msg.sender;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(DEFAULT_ADMIN_ROLE, governance);
        _setRoleAdmin(LENDER_ROLE, LENDER_ALLOWER_ROLE);

        _lenderRestrictionsEnabled = true;
    }

    /**
     * @inheritdoc IStandardRolesManager
     */
    function revokeDeployer() public onlyRole(DEFAULT_ADMIN_ROLE) {
        _revokeRole(DEFAULT_ADMIN_ROLE, _deployer);
    }

    /**
     * @inheritdoc IStandardRolesManager
     */
    function lenderRestrictionsEnabled() public view returns (bool) {
        return _lenderRestrictionsEnabled;
    }

    /**
     * @inheritdoc IStandardRolesManager
     */
    function toggleRestrictions() public onlyRole(DEFAULT_ADMIN_ROLE) {
        _lenderRestrictionsEnabled = !_lenderRestrictionsEnabled;
        emit RestrictionsToggled(_lenderRestrictionsEnabled);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isGovernance(address account) public view returns (bool) {
        return hasRole(DEFAULT_ADMIN_ROLE, account);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isBorrower(address account) public view returns (bool) {
        return hasRole(BORROWER_ROLE, account);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isRepayer(address account) public view returns (bool) {
        return hasRole(REPAYER_ROLE, account);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isOperator(address account) public view returns (bool) {
        return hasRole(OPERATOR_ROLE, account);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isLender(address account) public view returns (bool) {
        if (hasRole(NOT_ALLOWED_LENDER_ROLE, account)) return false;

        if (_lenderRestrictionsEnabled) return hasRole(LENDER_ROLE, account);

        return true;
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isProductFactory(address account) public view returns (bool) {
        return hasRole(PRODUCT_FACTORY_ROLE, account);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function proposeGovernanceRole(address account) public onlyRole(DEFAULT_ADMIN_ROLE) {
        if (isGovernance(account)) revert WRONG_INPUT();
        _pendingGovernanceRoles[account] = true;
    }

    /**
     * @inheritdoc IRolesManager
     */
    function acceptGovernanceRole() public {
        if (!_pendingGovernanceRoles[msg.sender]) revert CANNOT_ACCEPT_GOVERNANCE_ROLE();
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _pendingGovernanceRoles[msg.sender] = false;
    }

    /**
     * @dev Override of the `AccessControl.grantRole` public method to prevent admin role granting
     */
    function grantRole(bytes32 role, address account) public override {
        if (role == DEFAULT_ADMIN_ROLE) revert WRONG_INPUT();
        super.grantRole(role, account);
    }

    /**
     * @dev Batch extension of the `AccessControl.grantRole` public method
     */
    function batchGrantRole(bytes32 role, address[] memory accounts) public onlyRole(getRoleAdmin(role)) {
        if (role == DEFAULT_ADMIN_ROLE) revert WRONG_INPUT();
        for (uint256 i; i < accounts.length; ++i) {
            _grantRole(role, accounts[i]);
        }
    }

    /**
     * @dev Override of the `AccessControl.revokeRole` public method to prevent self admin role revoking
     */
    function revokeRole(bytes32 role, address account) public override {
        if (role == DEFAULT_ADMIN_ROLE && account == msg.sender) revert GOVERNANCE_CANNOT_SELF_REVOKE();
        super.revokeRole(role, account);
    }

    /**
     * @dev Batch extension of the `AccessControl.revokeRole` public method
     */
    function batchRevokeRole(bytes32 role, address[] memory accounts) public onlyRole(getRoleAdmin(role)) {
        for (uint256 i; i < accounts.length; ++i) {
            if (role == DEFAULT_ADMIN_ROLE && accounts[i] == msg.sender) revert GOVERNANCE_CANNOT_SELF_REVOKE();
            _revokeRole(role, accounts[i]);
        }
    }

    /**
     * @dev Override of the `AccessControl.renounceRole` public method to prevent admin role renouncing
     */
    function renounceRole(bytes32 role, address account) public virtual override {
        if (role == DEFAULT_ADMIN_ROLE) revert GOVERNANCE_CANNOT_SELF_REVOKE();
        super.renounceRole(role, account);
    }

    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override(AccessControl, IERC165) returns (bool) {
        return
            interfaceId == type(IRolesManager).interfaceId ||
            interfaceId == type(IStandardRolesManager).interfaceId ||
            super.supportsInterface(interfaceId);
    }
}
