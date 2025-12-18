// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IRewardsModule.sol';

/**
 * @title ITermRewardsModule
 * @author Atlendis Labs
 * @notice Interface of a Term Rewards module contract
 *         A module implementing this interface is meant to be controlled by a rewards manager.
 *         A position is staked with a locking duration, the rewards are computed and allocated at staking time.
 *         The rewards are unlocked at the end of the locking duration.
 *         If a user unstakes before the end of the locking duration, the rewards are lost.
 *         The ways to retrieve and distribute the rewards are specifics for each module type.
 */
interface ITermRewardsModule is IRewardsModule {
    /**
     * @notice Stake or the update a stake of a position at the module level
     *         Apart from the emitted event, the method is idempotent
     *         Only the Rewards Manager is able to trigger this method
     * @param positionId ID of the staked position
     * @param owner Owner of the staked position
     * @param rate Rate of the underlying position in pool token decimals
     * @param positionValue Value of the underlying position in pool token decimals
     * @param lockingDuration Duration of the locking in seconds
     *
     * Emits a {PositionStaked} or {LockRenewed} event. The params of the event varies according to the module type and is therefore not specified here but in the actual implementation's interface.
     */
    function stake(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    ) external;

    /**
     * @notice Estimate the rewards associated to a position for a locking duration
     * @param positionId ID of the staked position
     * @param owner Owner of the staked position
     * @param rate Rate of the underlying position in pool token decimals
     * @param positionValue Value of the underlying position in pool token decimals
     * @param lockingDuration Duration of the locking in seconds
     * @return positionRewards Rewards associated to the position and the locking duration if staked, in rewards token decimals
     */
    function estimateRewards(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    ) external view returns (uint256 positionRewards);

    /**
     * @notice Retrieve the term at which the reward is unlocked
     * @param positionId ID of the staked position
     * @return term The term at which the reward is unlocked, in unix seconds
     */
    function getTerm(uint256 positionId) external view returns (uint256 term);
}
