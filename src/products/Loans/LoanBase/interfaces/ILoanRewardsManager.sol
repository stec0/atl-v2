// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/rewards/IRewardsManager.sol';

/**
 * @title ILoanRewardsManager
 * @author Atlendis Labs
 * @notice Interface of the Loan Rewards Manager contract
 *         This interface completes the core IRewardsManager interface.
 *         Staking and batch staking is allowed, the locking duration is derived from the Loan contract.
 */
interface ILoanRewardsManager is IRewardsManager {
    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    /**
     * Thrown when the book building phase is over
     */
    error BOOK_BUILDING_PHASE_OVER();

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Stake a position in the contract
     *         The locking duration for the term rewards is chosen as the remaining time until end of book building phase plus the loan duration
     *         An associated staked position NFT is created for the owner
     * @param positionId ID of the position
     *
     * Emits a {PositionStaked} event
     */
    function stake(uint256 positionId) external;

    /**
     * @notice Stake a batch of positions in the contract
     *         The locking duration for the term rewards is chosen as the remaining time until end of book building phase plus the loan duration
     *         For each staked position, an associated staked position NFT is created for the owner
     * @param positionIds Array of IDs of the positions
     *
     * Emits a {PositionStaked} event for each staked position
     */
    function batchStake(uint256[] calldata positionIds) external;

    /**
     * @notice Update a staked position in the contract
     *         The locking duration for the term rewards is chosen as the remaining time until end of book building phase plus the loan duration
     *         A stake update propagates the stake of the position to the newly added modules since the last update or staking
     * @param positionId ID of the position
     *
     * Emits a {StakeUpdated} event
     */
    function updateStake(uint256 positionId) external;

    /**
     * @notice Update a batch of staked positions in the contract
     *         The locking duration for the term rewards is chosen as the remaining time until end of book building phase plus the loan duration
     * @param positionIds Array of IDs of the positions
     *
     * Emits a {StakeUpdated} event for each staked position
     */
    function batchUpdateStake(uint256[] calldata positionIds) external;
}
