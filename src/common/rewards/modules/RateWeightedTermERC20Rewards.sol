// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './TermERC20Rewards.sol';
import './interfaces/IRateWeightedTermERC20Rewards.sol';

/**
 * @title TermERC20Rewards
 * @author Atlendis Labs
 * @notice Implementation of the IRateWeightedTermERC20Rewards
 */
contract RateWeightedTermERC20Rewards is TermERC20Rewards, IRateWeightedTermERC20Rewards {
    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    // Maximum rate allowed in pool token decimals
    uint256 public maxRate;

    /*//////////////////////////////////////////////////////////////
                             CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev constructor
     * @param rewardsManager Address of the rewards manager contract
     * @param token Address of the ERC20 token contract
     * @param _distributionRate Amount of rewards per year and per position value and excluding the multiplier, in rewards token precision
     * @param _baseMultiplier Value of the base multiplier, in RAY
     * @param _maxMultiplier Value of the maximum multiplier allowed, in RAY
     * @param _maxRate Value of the maximum rate allowed in pool token decimals
     */
    constructor(
        address rewardsManager,
        address token,
        uint256 _distributionRate,
        uint256 _baseMultiplier,
        uint256 _maxMultiplier,
        uint256 _maxRate
    ) TermERC20Rewards(rewardsManager, token, _distributionRate, _baseMultiplier, _maxMultiplier) {
        maxRate = _maxRate;
    }

    /*//////////////////////////////////////////////////////////////
                          GOVERNANCE METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRateWeightedTermERC20Rewards
     */
    function updateMaxRate(uint256 _maxRate) public onlyGovernance {
        maxRate = _maxRate;
        emit MaxRateUpdated(_maxRate);
    }

    /*//////////////////////////////////////////////////////////////
                            PUBLIC METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRewardsModule
     */
    function allowsUpdateRate() public view override(RewardsModule, IRewardsModule) onlyRewardsManager returns (bool) {
        return false;
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Compute the multiplier
     *      Override of the `computeMultiplier` method of the parent `TermERC20Rewards`
     *      Method is free to be overriden by child contracts
     * @custom:param PositionId positionId ID of the staked position
     * @custom:param owner Owner of the staked position
     * @param rate Rate of the underlying position in pool token decimals
     * @custom:param value Value of the underlying position in pool token decimals
     * @param lockingDuration Duration of the locking in seconds
     * @return multiplier Computed multiplier in RAY
     */
    function computeMultiplier(
        uint256,
        address,
        uint256 rate,
        uint256,
        uint256 lockingDuration
    ) internal view virtual override returns (uint256 multiplier) {
        if (rate >= maxRate) return baseMultiplier;

        uint256 minLockingDuration = RewardsManager(REWARDS_MANAGER).minLockingDuration();
        uint256 maxLockingDuration = RewardsManager(REWARDS_MANAGER).maxLockingDuration();
        return
            baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration) * (maxRate - rate)) /
            (maxLockingDuration - minLockingDuration) /
            maxRate;
    }
}
