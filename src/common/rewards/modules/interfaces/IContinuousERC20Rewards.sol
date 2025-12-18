// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IContinuousRewardsModule.sol';

/**
 * @title IContinuousERC20Rewards
 * @author Atlendis Labs
 * @notice Interface of the Continuous ERC20 Rewards module contract
 *         This module is controlled by a rewards manager.
 *         The available rewards are ERC20 tokens. The available rewards to be distributed must be sent to the contract before any staking.
 *         The module will release a configured amount of rewards per second based on a controlled distribution rate, the rewards is then distributed to staked positions.
 *         The rewards are collected at each user action.

 *         An earnings per deposit variable is initialized at zero and represents how much rewards one unit of deposit at initialisation is entitled to.
 *         It is updated at each rewards collection based on the newly generated rewards and the total deposits.
 *         Rewards of a staked position are computed based on the staked position deposit, the earnings per deposit at staking time and the current earnings per deposit.
 *
 *         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.
 *         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.
 *
 *         The governance can update the distribution rate at any time.
 *         The governance can empty the contract balance that is not allocated to staked positions at any time.
 */
interface IContinuousERC20Rewards is IContinuousRewardsModule {
    /**
     * @notice Thrown when a value of zero has been given for the rate
     */
    error INVALID_ZERO_RATE();

    /**
     * @notice Emitted when a position has been staked
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param rate Rate of the position in pool token decimals
     * @param positionValue Value of the position at staking time in pool token decimals
     */
    event PositionStaked(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue);

    /**
     * @notice Emitted when a position has been unstaked
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param positionRewards Value of the position rewards in rewards token decimals
     */
    event PositionUnstaked(uint256 indexed positionId, address indexed owner, uint256 positionRewards);

    /**
     * @notice Emitted when rewards of a staked position has been claimed
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param positionRewards Value of the position rewards in rewards token decimals
     */
    event RewardsClaimed(uint256 indexed positionId, address indexed owner, uint256 positionRewards);

    /**
     * @notice Emitted when rewards are colleted
     * @param pendingRewards Amount of rewards to be collected in rewards token decimals
     * @param earningsPerDeposit Value of the computed earning per deposit ratio in RAY
     */
    event RewardsCollected(uint256 pendingRewards, uint256 earningsPerDeposit);

    /**
     * @notice Emitted when the distributed amount of rewards per year has been updated
     * @param distributedAmountPerYear Value of the new distributed amount of rewards per year in rewards token precision
     */
    event DistributedAmountPerYearUpdated(uint256 distributedAmountPerYear);

    /**
     * @notice Emitted when the contract balance has been emptied
     * @param recipient Recipient address
     * @param amount Transferred amount in rewards token decimals
     */
    event Emptied(address recipient, uint256 amount);

    /**
     * @notice Update the distributed amount of rewards per year
     * @param distributedAmountPerYear Value of the new distributed amount of rewards per year in rewards token precision
     *
     * Emits a {DistributedAmountPerYearUpdated} event
     */
    function updateDistributedAmountPerYear(uint256 distributedAmountPerYear) external;

    /**
     * @notice Transfer the unallocated ERC20 balance of the contract to a recipient
     * @param recipient Recipient address
     *
     * Emits a {Emptied} event
     */
    function empty(address recipient) external;
}
