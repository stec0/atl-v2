// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../common/rewards/IRewardsManager.sol';

/**
 * @title IRCLRewardsManager
 * @author Atlendis Labs
 * @notice Interface of the Revolving Credit Lines Rewards Manager contract
 *         This interface completes the core IRewardsManager interface.
 *         Staking and batch staking is allowed, the locking duration is chosen by the user.
 *         In addition to the allowed actions in IRewardsManager, the user is allowed to opt out the underlying staked position of the next loan.
 */
interface IRCLRewardsManager is IRewardsManager {
    /**
     * @notice Emitted when the delta opt out locking duration value has been updated
     * @param deltaOptOutLockingDuration Delta exit locking duration in seconds
     */
    event DeltaOptOutLockingDurationUpdated(uint256 deltaOptOutLockingDuration);

    /**
     * @notice Stake a position in the contract
     *         An associated staked position NFT is created for the owner
     * @param positionId ID of the position
     * @param lockingDuration Locking duration related to term rewards modules, a value of 0 will not generate term rewards, in seconds
     *
     * Emits a {PositionStaked} event
     */
    function stake(uint256 positionId, uint256 lockingDuration) external;

    /**
     * @notice Stake a batch of positions in the contract
     *         For each staked position, an associated staked position NFT is created for the owner
     * @param positionIds Array of IDs of the positions
     * @param lockingDuration Locking duration related to term rewards modules, a value of 0 will not generate term rewards, in seconds
     *
     * Emits a {PositionStaked} event for each staked position
     */
    function batchStake(uint256[] calldata positionIds, uint256 lockingDuration) external;

    /**
     * @notice Update a staked position in the contract
     *         A stake update performs the following actions:
     *          - propagate the stake of the position to the newly added modules since the last update or staking,
     *          - renew the locking duration of the position for the term rewards modules where the term has been reached.
     * @param positionId ID of the position
     * @param lockingDuration Locking duration related to term rewards modules, a value of 0 will not update the term rewards, in seconds
     *
     * Emits a {StakeUpdated} event
     */
    function updateStake(uint256 positionId, uint256 lockingDuration) external;

    /**
     * @notice Update a batch of staked positions in the contract
     * @param positionIds Array of IDs of the positions
     * @param lockingDuration Locking duration related to term rewards modules, a value of 0 will not update the term rewards, in seconds
     *
     * Emits a {StakeUpdated} event for each staked position
     */
    function batchUpdateStake(uint256[] calldata positionIds, uint256 lockingDuration) external;

    /**
     * @notice Opt out a borrowed position from the next loan, remove it from the borrowable funds
     *         The term rewards are kept if all the terms are not too long after maturity of the current loan
     *         The generation of continuous rewards is stopped
     *         This method is meant to be a wrapper around the {IRevolvingCreditLine.optOut} method
     * @param positionId The ID of the position
     */
    function optOut(uint256 positionId) external;

    /**
     * @notice Update the allowed delta locking duration for opted out position
     * @param deltaOptOutLockingDuration Value of the new delta exit locking duration in seconds
     *
     * Emits a {DeltaOptOutLockingDurationUpdated} event
     */
    function updateDeltaOptOutLockingDuration(uint256 deltaOptOutLockingDuration) external;
}
