// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IContinuousRewardsModule.sol';

/**
 * @title ICustodianRewards
 * @author Atlendis Labs
 * @notice Interface of the Custodian Rewards module contract
 *         This module is controlled by a rewards manager.
 *         It allows to retrieve the generated rewards by a custodian contract and distribute them to staked positions.
 *         The rewards are collected at each user action, see {IPoolCustodian} for more details about rewards collection in Pool Custodian contract.
 *
 *         A liquidity ratio is initialized at one and is used to compute the adjusted amount of a staked position.
 *         It represents how much rewards one unit of adjusted amount is entitled to.
 *         It is updated at each rewards collection based on the newly generated rewards and the total adjusted amount of staked positions.
 *         The adjusted amount of a position is defined at staking time based on current liquidity ratio and position value.
 *         Rewards of a staked position are computed based on the staked position adjusted amount and the current liquidity ratio.
 *
 *         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.
 *         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.
 */
interface ICustodianRewards is IContinuousRewardsModule {
    /**
     * @notice Emitted when a position has been staked
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param rate Rate of the position in pool token decimals
     * @param positionValue Value of the position at staking time in pool token decimals
     * @param adjustedAmount Value of the computed adjusted amount in pool token decimals
     */
    event PositionStaked(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 adjustedAmount
    );

    /**
     * @notice Emitted when a position has been unstaked
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param positionRewards Value of the position rewards in pool token decimals
     */
    event PositionUnstaked(uint256 indexed positionId, address indexed owner, uint256 positionRewards);

    /**
     * @notice Emitted when rewards of a staked position has been claimed
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param positionRewards Value of the position rewards in pool token decimals
     * @param adjustedAmountDecrease Value of the computed decrease in adjusted amount in pool token decimals
     */
    event RewardsClaimed(
        uint256 indexed positionId,
        address indexed owner,
        uint256 positionRewards,
        uint256 adjustedAmountDecrease
    );

    /**
     * @notice Emitted when rewards are colleted
     * @param rewards Total amount of collected rewards in pool token decimals
     * @param liquidityRatio Value of the computed liquidity ratio in RAY
     * @param unallocatedRewards Amount of unallocated rewards in pool token decimals
     */
    event RewardsCollected(uint256 rewards, uint256 liquidityRatio, uint256 unallocatedRewards);
}
