// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';
import '../roles-manager/interfaces/IManaged.sol';
import '../../interfaces/ITimelock.sol';

/**
 * @notice IPoolCustodian
 * @author Atlendis Labs
 * @notice Interface of the Custodian contract
 *         A custodian contract is associated to a product contract.
 *         It receives funds by the associated product contract.
 */
interface IPoolCustodian is IERC165, IManaged {
    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Thrown when sender is not the setup pool address
     * @param sender Sender address
     * @param pool Pool address
     */
    error ONLY_POOL(address sender, address pool);

    /**
     * @notice Thrown when sender is not a product factory
     */
    error ONLY_PRODUCT_FACTORY();

    /**
     * @notice Thrown when trying to initialize an already initialized pool
     * @param pool Address of the already initialized pool
     */
    error POOL_ALREADY_INITIALIZED(address pool);

    /**
     * @notice Thrown when trying to withdraw an amount of deposits higher than what is available
     */
    error NOT_ENOUGH_DEPOSITS();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when tokens have been deposited to the custodian using current adapter and yield provider
     * @param amount Deposited amount of tokens
     * @param adapter Address of the adapter
     * @param yieldProvider Address of the yield provider
     **/
    event Deposited(uint256 amount, address from, address adapter, address yieldProvider);

    /**
     * @notice Emitted when tokens have been withdrawn from the custodian using current adapter and yield provider
     * @param amount Withdrawn amount of tokens
     * @param to Recipient address
     * @param adapter Address of the adapter
     * @param yieldProvider Address of the yield provider
     **/
    event Withdrawn(uint256 amount, address to, address adapter, address yieldProvider);

    /**
     * @notice Emitted when pool has been initialized
     * @param pool Address of the pool
     */
    event PoolInitialized(address pool);

    /*//////////////////////////////////////////////////////////////
                             VIEW METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Retrieve the decimals of the underlying asset
     * @return decimals Decimals of the underlying asset
     */
    function getAssetDecimals() external view returns (uint256 decimals);

    /**
     * @notice Returns the token address of the custodian and the decimals number
     * @return token Token address
     * @return decimals Decimals number
     */
    function getTokenConfiguration() external view returns (address token, uint256 decimals);

    /*//////////////////////////////////////////////////////////////
                          DEPOSIT MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Deposit tokens to the custodian
     * Collects pending rewards before depositing
     * @param amount Amount to deposit
     *
     * Emits a {Deposited} event
     **/
    function deposit(uint256 amount, address from) external;

    /**
     * @notice Exceptional deposit from the governance directly, bypassing the underlying pool
     * Collects pending rewards before depositing
     * @param amount Amount to deposit
     *
     * Emits a {Deposited} event
     **/
    function exceptionalDeposit(uint256 amount) external;

    /**
     * @notice Withdraw tokens from the custodian
     * Collects pending rewards before withdrawing
     * @param amount Amount to withdraw
     * @param to Recipient address
     *
     * Emits a {Withdrawn} event
     **/
    function withdraw(uint256 amount, address to) external;

    /**
     * @notice Withdraw all the deposited tokens from the custodian
     * Collects pending rewards before withdrawing
     * @param to Recipient address
     * @return withdrawnAmount The withdrawn amount
     *
     * Emits a {Withdrawn} event
     **/
    function withdrawAllDeposits(address to) external returns (uint256 withdrawnAmount);

    /*//////////////////////////////////////////////////////////////
                          GOVERNANCE METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Initialize and block the address of the pool for the custodian
     * @param pool Address of the pool
     *
     * Emits a {PoolInitialized} event
     */
    function initializePool(address pool) external;
}
