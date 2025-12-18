// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './ITermRewardsModule.sol';

/**
 * @title ILiquidERC20Rewards
 * @author Atlendis Labs
 * @notice Interface of the Term ERC20 Rewards module contract
 *         This module is controlled by a rewards manager.
 *         The available rewards are ERC20 tokens. The available rewards to be distributed must be sent to the contract before any staking.
 *
 *         Amount of rewards of a staked position are computed and allocated at staking time according to various parameters:
 *         - the value of the position,
 *         - the locking duration,
 *         - the distribution rate, controlled by governance,
 *         - a multiplier computed from the locking duration.
 *         The multiplier is a value between two bounds, the base multiplier and the max multiplier, controlled by governance.
 *         The multiplier is obtained as the base multiplier when the locking duration is the minimum locking duration.
 *         The multiplier is obtained as the max multiplier when the locking duration is the maximum locking duration.
 *
 *         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.
 *         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.
 *
 *         The governance can update the distribution rate at any time.
 *         The governance can update the multiplier bounds at any time.
 *         The governance can empty the contract balance that is not allocated to staked positions at any time.
 */
interface ITermERC20Rewards is ITermRewardsModule {
    /**
     * @notice Thrown when a value of zero has been given for the rate
     */
    error INVALID_ZERO_RATE();

    /**
     * @notice Thrown when the base multiplier value is too low
     * @param actualValue Given value for the base multiplier
     * @param minimumValue Minimum value for the base multiplier in RAY
     */
    error INVALID_BASE_MULTIPLIER_TOO_LOW(uint256 actualValue, uint256 minimumValue);

    /**
     * @notice Thrown when the max multiplier parameter is too low with respect to the base multiplier
     * @param baseMultiplier Value of the base multiplier in RAY
     * @param receivedValue Received value for the max multiplier
     */
    error INVALID_TOO_LOW_MAX_MULTIPLIER(uint256 baseMultiplier, uint256 receivedValue);

    /**
     * @notice Emitted when a position has been staked
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param rate Rate of the position at staking time in pool token decimals
     * @param positionValue Value of the position at staking time in pool token decimals
     * @param lockingDuration Duration of locking in order to unlock rewards in seconds
     * @param positionRewards Value of the position rewards if the lock is held in rewards token decimals
     */
    event PositionStaked(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration,
        uint256 positionRewards
    );

    /**
     * @notice Emitted when a lock has been renewed
     * @param positionId ID of the position
     * @param owner Address of the owner of the position
     * @param rate Rate of the position at staking time in pool token decimals
     * @param positionValue Value of the position at staking time in pool token decimals
     * @param lockingDuration Duration of locking in order to unlock rewards in seconds
     * @param positionRewards Value of the position rewards if the lock is held in rewards token decimals
     */
    event LockRenewed(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration,
        uint256 positionRewards
    );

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
     * @notice Emitted when the distribution rate has been updated
     * @param distributionRate Value of the new distribution rate in rewards token decimals
     */
    event DistributionRateUpdated(uint256 distributionRate);

    /**
     * @notice Emitted when the multipliers have been updated
     * @param baseMultiplier Value of the new base multiplier in RAY
     * @param maxMultiplier Value of the new max multiplier in RAY
     */
    event MultipliersUpdated(uint256 baseMultiplier, uint256 maxMultiplier);

    /**
     * @notice Emitted when the contract balance has been emptied
     * @param recipient Recipient address
     * @param amount Transferred amount in rewards token decimals
     */
    event Emptied(address recipient, uint256 amount);

    /**
     * @notice Update the distribution rate
     * @param distributionRate Value of the new distribution rate in rewards token decimals
     *
     * Emits a {DistributionRateUpdated} event
     */
    function updateDistributionRate(uint256 distributionRate) external;

    /**
     * @notice Update the multipliers
     * @param baseMultiplier Value of the new base multiplier in RAY
     * @param maxMultiplier Value of the new max multiplier in RAY
     *
     * Emits a {MultipliersUpdated} event
     */
    function updateMultipliers(uint256 baseMultiplier, uint256 maxMultiplier) external;

    /**
     * @notice Transfer the unallocated ERC20 balance of the contract to a recipient
     * @param recipient Recipient address
     *
     * Emits a {Emptied} event
     */
    function empty(address recipient) external;
}
