// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IRewardsModule.sol';

/**
 * @title IContinuousRewardsModule
 * @author Atlendis Labs
 * @notice Interface of a Continuous Rewards module contract
 *         A module implementing this interface is meant to be controlled by a rewards manager.
 *         It allows to retrieve rewards and continuously distribute them to staked positions.
 *         The ways to retrieve and distribute the rewards are specifics for each module type.
 */
interface IContinuousRewardsModule is IRewardsModule {
    /**
     * @notice Stake a position at the module level
     *         The method is idempotent
     *         Only the Rewards Manager is able to trigger this method
     * @param positionId ID of the staked position
     * @param owner Owner of the staked position
     * @param rate Rate of the underlying position in pool token decimals
     * @param positionValue Value of the underlying position in pool token decimals
     *
     * Emits a {PositionStaked}. The params of the event varies according to the module type and is therefore not specified here but in the actual implementation's interface.
     */
    function stake(uint256 positionId, address owner, uint256 rate, uint256 positionValue) external;
}
