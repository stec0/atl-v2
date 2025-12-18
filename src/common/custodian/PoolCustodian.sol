// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/access/AccessControl.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/utils/introspection/ERC165.sol';

import '../custodian/IPoolCustodian.sol';
import '../roles-manager/interfaces/IRolesManager.sol';

/**
 * @title PoolCustodian
 * @author Atlendis Labs
 */
contract PoolCustodian is ERC165, IPoolCustodian {
    /*//////////////////////////////////////////////////////////////
                              LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using SafeERC20 for ERC20;

    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    // constants
    uint256 public constant WAD = 1e18;
    uint256 public constant RAY = 1e27;

    // addresses
    ERC20 public token; // Custodian token - not updatable
    address public pool; // Pool address - not updatable
    IRolesManager public rolesManager; // Roles manager

    // balances
    uint256 public depositedBalance; // Original token balance deposited to custodian

    /*//////////////////////////////////////////////////////////////
                             CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor
     * @param _rolesManager Roles manager contract
     * @param _token ERC20 contract of the token
     */
    constructor(IRolesManager _rolesManager, ERC20 _token) {
        if (!ERC165(address(_rolesManager)).supportsInterface(type(IRolesManager).interfaceId)) revert WRONG_INPUT();
        if (address(_token) == address(0)) revert ZERO_ADDRESS_NOT_ALLOWED();

        token = _token;
        rolesManager = _rolesManager;
    }

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to governance only
     */
    modifier onlyGovernance() {
        if (!rolesManager.isGovernance(msg.sender)) revert ONLY_GOVERNANCE();
        _;
    }

    /**
     * @dev Restrict the sender to pool only
     */
    modifier onlyPool() {
        if (msg.sender != pool) revert ONLY_POOL(msg.sender, pool);
        _;
    }

    /**
     * @dev Restrict the sender to product factory only
     */
    modifier onlyProductFactory() {
        if (!rolesManager.isProductFactory(msg.sender)) revert ONLY_PRODUCT_FACTORY();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IPoolCustodian
     */
    function getAssetDecimals() external view returns (uint256) {
        return token.decimals();
    }

    /**
     * @inheritdoc IERC165
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC165, IERC165) returns (bool) {
        return interfaceId == type(IPoolCustodian).interfaceId || super.supportsInterface(interfaceId);
    }

    /**
     * @inheritdoc IManaged
     */
    function getRolesManager() public view returns (IRolesManager) {
        return rolesManager;
    }

    /**
     * @inheritdoc IPoolCustodian
     */
    function getTokenConfiguration() public view returns (address, uint256) {
        return (address(token), token.decimals());
    }

    /*//////////////////////////////////////////////////////////////
                          DEPOSIT MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IPoolCustodian
     */
    function deposit(uint256 amount, address from) public onlyPool {
        _deposit(amount, from);
    }

    /**
     * @inheritdoc IPoolCustodian
     */
    function exceptionalDeposit(uint256 amount) external onlyGovernance {
        _deposit(amount, msg.sender);
    }

    /**
     * @inheritdoc IPoolCustodian
     */
    function withdraw(uint256 amount, address to) public onlyPool {
        if (amount > depositedBalance) revert NOT_ENOUGH_DEPOSITS();

        depositedBalance -= amount;

        token.safeTransfer(to, amount);

        emit Withdrawn(amount, to, address(0), address(0));
    }

    /**
     * @inheritdoc IPoolCustodian
     */
    function withdrawAllDeposits(address to) public onlyPool returns (uint256) {
        uint256 amount = depositedBalance;

        depositedBalance = 0;

        if (amount > 0) token.safeTransfer(to, amount);

        emit Withdrawn(amount, to, address(0), address(0));

        return amount;
    }

    /*//////////////////////////////////////////////////////////////
                          GOVERNANCE METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IManaged
     */
    function updateRolesManager(address _rolesManager) public onlyGovernance {
        if (!ERC165(_rolesManager).supportsInterface(type(IRolesManager).interfaceId)) revert WRONG_INPUT();

        rolesManager = IRolesManager(_rolesManager);
        emit RolesManagerUpdated(address(rolesManager));
    }

    /**
     * @inheritdoc IPoolCustodian
     */
    function initializePool(address _pool) public onlyProductFactory {
        if (pool != address(0)) revert POOL_ALREADY_INITIALIZED(pool);
        if (_pool == address(0)) revert ZERO_ADDRESS_NOT_ALLOWED();

        pool = _pool;
        emit PoolInitialized(pool);
    }

    /*//////////////////////////////////////////////////////////////
                           PRIVATE METHODS
    //////////////////////////////////////////////////////////////*/

    function _deposit(uint256 amount, address from) private {
        depositedBalance += amount;

        token.safeTransferFrom(from, address(this), amount);

        emit Deposited(amount, from, address(0), address(0));
    }
}
