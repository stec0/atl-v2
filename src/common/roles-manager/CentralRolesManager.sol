// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/access/AccessControl.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/ERC165.sol';

import './interfaces/ICentralRolesManager.sol';

/**
 * @title CentralRolesManager
 */
contract CentralRolesManager is AccessControl, ICentralRolesManager {
    // GENERAL ROLES
    bytes32 public constant LENDER_ALLOWER_ROLE = keccak256('LENDER_ALLOWER_ROLE');
    bytes32 public constant PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');

    // POOL SPECIFIC ROLES
    bytes32 public constant BORROWER_ROLE = keccak256('BORROWER_ROLE');
    bytes32 public constant REPAYER_ROLE = keccak256('REPAYER_ROLE');
    bytes32 public constant MANAGER_ROLE = keccak256('MANAGER_ROLE');

    // SETTINGS DEPENDENT ROLES
    bytes32 public constant OPERATOR_ROLE = keccak256('OPERATOR_ROLE');
    bytes32 public constant LENDER_ROLE = keccak256('LENDER_ROLE');
    bytes32 public constant NOT_ALLOWED_LENDER_ROLE = keccak256('NOT_ALLOWED_LENDER_ROLE');

    mapping(address => string) public linkedContractsToPool;

    mapping(string => bool) public poolSpecificLenderEnabled;
    mapping(string => bool) public poolSpecificOperatorEnabled;
    mapping(string => bool) public poolSpecificRestrictionsDisabled;
    mapping(address => bool) public pendingGovernanceRoles;

    /**
     * @dev Constructor
     * @param governance Address of the governance
     */
    constructor(address governance) {
        _grantRole(DEFAULT_ADMIN_ROLE, governance);
        _setRoleAdmin(LENDER_ROLE, LENDER_ALLOWER_ROLE);
    }

    /*//////////////////////////////////////////////////////////////
                        PUBLIC VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRolesManager
     */
    function isGovernance(address account) public view returns (bool) {
        return hasRole(DEFAULT_ADMIN_ROLE, account);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isLenderAllower(address account) public view returns (bool) {
        return hasRole(LENDER_ALLOWER_ROLE, account);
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
    function isBorrower(address account) public view returns (bool) {
        string memory pool = linkedContractsToPool[msg.sender];
        if (bytes(pool).length == 0) return false;
        return _isBorrower(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isBorrower(address account, string memory pool) public view returns (bool) {
        if (bytes(pool).length == 0) return false;
        return _isBorrower(account, pool);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isRepayer(address account) public view returns (bool) {
        string memory pool = linkedContractsToPool[msg.sender];
        if (bytes(pool).length == 0) return false;
        return _isRepayer(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isRepayer(address account, string memory pool) public view returns (bool) {
        if (bytes(pool).length == 0) return false;
        return _isRepayer(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isManager(address account) public view returns (bool) {
        string memory pool = linkedContractsToPool[msg.sender];
        if (bytes(pool).length == 0) return false;
        return _isManager(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isManager(address account, string memory pool) public view returns (bool) {
        if (bytes(pool).length == 0) return false;
        return _isManager(account, pool);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isOperator(address account) public view returns (bool) {
        string memory pool = linkedContractsToPool[msg.sender];
        if (bytes(pool).length == 0) return false;
        return _isOperator(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isOperator(address account, string memory pool) public view returns (bool) {
        if (bytes(pool).length == 0) return false;
        return _isOperator(account, pool);
    }

    /**
     * @inheritdoc IRolesManager
     */
    function isLender(address account) public view returns (bool) {
        string memory pool = linkedContractsToPool[msg.sender];
        if (bytes(pool).length == 0) return false;
        return _isLender(account, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function isLender(address account, string memory pool) public view returns (bool) {
        if (bytes(pool).length == 0) return false;
        return _isLender(account, pool);
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Internal function to check if an address has a borrower role
     * @param account Address to check
     * @param pool Pool identifier to check the address against
     * @return _ True if the address has a borrower role for the target pool, false otherwise
     */
    function _isBorrower(address account, string memory pool) internal view returns (bool) {
        bytes32 roleForPool = keccak256(abi.encodePacked(BORROWER_ROLE, pool));
        return hasRole(roleForPool, account);
    }

    /**
     * @notice Internal function to check if an address has a repayer role
     * @param account Address to check
     * @param pool Pool identifier to check the address against
     * @return _ True if the address has a repayer role for the target pool, false otherwise
     */
    function _isRepayer(address account, string memory pool) internal view returns (bool) {
        bytes32 roleForPool = keccak256(abi.encodePacked(REPAYER_ROLE, pool));
        return hasRole(roleForPool, account);
    }

    /**
     * @notice Internal function to check if an address has a manager role
     * @param account Address to check
     * @param pool Pool identifier to check the address against
     * @return _ True if the address has a manager role for the target pool, false otherwise
     */
    function _isManager(address account, string memory pool) internal view returns (bool) {
        bytes32 roleForPool = keccak256(abi.encodePacked(MANAGER_ROLE, pool));
        return hasRole(roleForPool, account);
    }

    /**
     * @notice Internal function to check if an address has an operator role
     * @dev The operator role can be either pool specific or not, if it's the latter the pool parameter is ignored
     * @param account Address to check
     * @param pool Pool identifier to check the address against
     * @return _ True if the address has a operator role for the target pool, false otherwise
     */
    function _isOperator(address account, string memory pool) internal view returns (bool) {
        if (poolSpecificOperatorEnabled[pool]) {
            bytes32 roleForPool = keccak256(abi.encodePacked(OPERATOR_ROLE, pool));
            return hasRole(roleForPool, account);
        }
        return hasRole(OPERATOR_ROLE, account);
    }

    /**
     * @notice Internal function to check if an address has a lender role
     * @dev The lender role can be either pool specific or not, if it's the latter the pool parameter is ignored
     * @param account Address to check
     * @param pool Pool identifier to check the address against
     * @return _ True if the address has a lender role for the target pool, false otherwise
     */
    function _isLender(address account, string memory pool) internal view returns (bool) {
        if (poolSpecificLenderEnabled[pool]) {
            bytes32 roleForPool = keccak256(abi.encodePacked(NOT_ALLOWED_LENDER_ROLE, pool));
            if (hasRole(roleForPool, account)) return false;
            roleForPool = keccak256(abi.encodePacked(LENDER_ROLE, pool));
            if (!poolSpecificRestrictionsDisabled[pool]) return hasRole(roleForPool, account);
            return true;
        } else {
            if (hasRole(NOT_ALLOWED_LENDER_ROLE, account)) return false;
            return hasRole(LENDER_ROLE, account);
        }
    }

    /*//////////////////////////////////////////////////////////////
                        GOVERNANCE SETTERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ICentralRolesManager
     */
    function linkContractToPool(address linkedContract, string memory pool) public onlyRole(DEFAULT_ADMIN_ROLE) {
        if (bytes(pool).length == 0) revert WRONG_INPUT();
        linkedContractsToPool[linkedContract] = pool;
        emit LinkedContractToPool(linkedContract, pool);
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function togglePoolSpecificLender(string memory pool) public onlyRole(DEFAULT_ADMIN_ROLE) {
        bytes32 lenderRoleForPool = keccak256(abi.encodePacked(LENDER_ROLE, pool));
        if (!poolSpecificLenderEnabled[pool]) {
            _setRoleAdmin(lenderRoleForPool, LENDER_ALLOWER_ROLE);
        } else {
            _setRoleAdmin(lenderRoleForPool, DEFAULT_ADMIN_ROLE);
        }
        poolSpecificLenderEnabled[pool] = !poolSpecificLenderEnabled[pool];
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function togglePoolSpecificOperator(string memory pool) public onlyRole(DEFAULT_ADMIN_ROLE) {
        poolSpecificOperatorEnabled[pool] = !poolSpecificOperatorEnabled[pool];
    }

    /**
     * @inheritdoc ICentralRolesManager
     */
    function toggleRestrictionsForPool(string memory pool) public onlyRole(DEFAULT_ADMIN_ROLE) {
        poolSpecificRestrictionsDisabled[pool] = !poolSpecificRestrictionsDisabled[pool];
        emit RestrictionsToggledForPool(poolSpecificRestrictionsDisabled[pool], pool);
    }

    /*//////////////////////////////////////////////////////////////
                        GOVERNANCE ROLE MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRolesManager
     */
    function proposeGovernanceRole(address account) public onlyRole(DEFAULT_ADMIN_ROLE) {
        if (isGovernance(account)) revert WRONG_INPUT();
        pendingGovernanceRoles[account] = true;
    }

    /**
     * @inheritdoc IRolesManager
     */
    function acceptGovernanceRole() public {
        if (!pendingGovernanceRoles[msg.sender]) revert CANNOT_ACCEPT_GOVERNANCE_ROLE();
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        pendingGovernanceRoles[msg.sender] = false;
    }

    /*//////////////////////////////////////////////////////////////
                        ROLES MANAGEMENT SETTERS
    //////////////////////////////////////////////////////////////*/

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

    /*//////////////////////////////////////////////////////////////
                            OTHER
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override(AccessControl, IERC165) returns (bool) {
        return interfaceId == type(IRolesManager).interfaceId || super.supportsInterface(interfaceId);
    }
}
