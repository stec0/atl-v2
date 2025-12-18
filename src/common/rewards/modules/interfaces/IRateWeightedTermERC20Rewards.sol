// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './ITermERC20Rewards.sol';

/**
 * @title IRateWeightedTermERC20Rewards
 * @author Atlendis Labs
 * @notice Interface extension of the ITermERC20Rewards
 *         A maximum rate parameter is added.
 *         Rate is taken into account when computing the multiplier, i.e. smaller rate means higher multiplier.
 *         Positions with rate above this parameter have the minimum multiplier and are allocated base rewards only.
 */
interface IRateWeightedTermERC20Rewards is ITermERC20Rewards {
    /**
     * @notice Emitted when the max rate has been updated
     * @param maxRate Updated max rate value in pool token decimals
     */
    event MaxRateUpdated(uint256 maxRate);

    /**
     * @notice Update max rate
     * @param maxRate New max rate value in pool token decimals
     *
     * Emits a {MaxRateUpdated} event.
     */
    function updateMaxRate(uint256 maxRate) external;
}
