// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import '../../../libraries/FixedPointMathLib.sol';
import './interfaces/ITermERC20Rewards.sol';
import '../RewardsManager.sol';
import './RewardsModule.sol';

/**
 * @title TermERC20Rewards
 * @author Atlendis Labs
 * @notice Implementation of the ITermERC20Rewards
 */
contract TermERC20Rewards is ITermERC20Rewards, RewardsModule {
    /*//////////////////////////////////////////////////////////////
                              LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using SafeERC20 for ERC20;
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                               STRUCTS
    //////////////////////////////////////////////////////////////*/
    struct StakedPosition {
        // Timestamp at which the rewards will be unlocked, in unix seconds
        uint256 rewardsTimestamp;
        // Amount of rewards that will be unlocked at the end of the locking duration, in rewards token decimals
        uint256 rewards;
        // Amount of rewards that have been unlocked in previous terms but not claimed, in rewards token decimals
        uint256 unlockedRewards;
    }

    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/
    uint256 private constant SECONDS_PER_YEAR = 365 days;
    uint256 constant RAY = 1e27;

    // Rewards token
    ERC20 public immutable TOKEN;
    // One according to pool token decimals
    uint256 public immutable POOL_TOKEN_ONE;

    // Maximum multiplier allowed in RAY
    uint256 public maxMultiplier;
    // Base multiplier in RAY
    uint256 public baseMultiplier;
    // Amount of rewards per year and per position value and excluding the multiplier, in rewards token precision
    uint256 public distributionRate;

    // Allocated rewards that have not been distributed yet in rewards token decimals
    uint256 public pendingRewards;

    // position ID -> staked position
    mapping(uint256 => StakedPosition) public stakedPositions;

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
     */
    constructor(
        address rewardsManager,
        address token,
        uint256 _distributionRate,
        uint256 _baseMultiplier,
        uint256 _maxMultiplier
    ) RewardsModule(rewardsManager) {
        if (_distributionRate == 0) revert INVALID_ZERO_RATE();
        validateMultipliers(_baseMultiplier, _maxMultiplier);

        distributionRate = _distributionRate;
        baseMultiplier = _baseMultiplier;
        maxMultiplier = _maxMultiplier;

        TOKEN = ERC20(token);
        POOL_TOKEN_ONE = RewardsManager(rewardsManager).POSITION_MANAGER().ONE();
    }

    /*//////////////////////////////////////////////////////////////
                          GOVERNANCE METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ITermERC20Rewards
     */
    function updateDistributionRate(uint256 _distributionRate) public onlyGovernance {
        if (_distributionRate == 0) revert INVALID_ZERO_RATE();
        distributionRate = _distributionRate;

        emit DistributionRateUpdated(_distributionRate);
    }

    /**
     * @inheritdoc ITermERC20Rewards
     */
    function updateMultipliers(uint256 _baseMultiplier, uint256 _maxMultiplier) public onlyGovernance {
        validateMultipliers(_baseMultiplier, _maxMultiplier);

        baseMultiplier = _baseMultiplier;
        maxMultiplier = _maxMultiplier;

        emit MultipliersUpdated(baseMultiplier, maxMultiplier);
    }

    /**
     * @inheritdoc ITermERC20Rewards
     */
    function empty(address recipient) public onlyGovernance {
        uint256 transferredAmount = transferUnallocatedRewards(recipient);
        emit Emptied(recipient, transferredAmount);
    }

    /*//////////////////////////////////////////////////////////////
                            PUBLIC METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ITermRewardsModule
     */
    function stake(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    ) public onlyRewardsManager {
        if (block.timestamp < stakedPositions[positionId].rewardsTimestamp) return;

        bool isAlreadyStaked = isStaked(positionId);

        uint256 positionRewards = getPositionRewards(positionId, owner, rate, positionValue, lockingDuration);
        registerRewards(positionId, lockingDuration, positionRewards);

        if (isAlreadyStaked) {
            emit LockRenewed(positionId, owner, rate, positionValue, lockingDuration, positionRewards);
        } else {
            emit PositionStaked(positionId, owner, rate, positionValue, lockingDuration, positionRewards);
        }
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function unstake(uint256 positionId, address owner) public onlyRewardsManager {
        StakedPosition memory stakedPosition = stakedPositions[positionId];

        pendingRewards -= stakedPosition.rewards + stakedPosition.unlockedRewards;
        delete stakedPositions[positionId];

        uint256 positionRewards = stakedPosition.unlockedRewards;
        if (block.timestamp >= stakedPosition.rewardsTimestamp && stakedPosition.rewards > 0) {
            positionRewards += stakedPosition.rewards;
        }

        if (positionRewards > 0) {
            TOKEN.safeTransfer(owner, positionRewards);
        }

        emit PositionUnstaked(positionId, owner, positionRewards);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function claimRewards(uint256 positionId, address owner) public onlyRewardsManager {
        StakedPosition storage stakedPosition = stakedPositions[positionId];

        uint256 positionRewards = stakedPosition.unlockedRewards;
        if (block.timestamp >= stakedPosition.rewardsTimestamp && stakedPosition.rewards > 0) {
            positionRewards += stakedPosition.rewards;
            stakedPosition.rewards = 0;
        }

        if (positionRewards == 0) return;

        stakedPosition.unlockedRewards = 0;
        pendingRewards -= positionRewards;

        TOKEN.safeTransfer(owner, positionRewards);

        emit RewardsClaimed(positionId, owner, positionRewards);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function isStaked(uint256 positionId) public view override returns (bool) {
        return stakedPositions[positionId].rewardsTimestamp > 0;
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function getRewards(uint256 positionId) public view returns (uint256 positionRewards) {
        StakedPosition memory stakedPosition = stakedPositions[positionId];

        if (block.timestamp < stakedPosition.rewardsTimestamp) return stakedPosition.unlockedRewards;

        return stakedPosition.unlockedRewards + stakedPosition.rewards;
    }

    /**
     * @inheritdoc ITermRewardsModule
     */
    function estimateRewards(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    ) public view returns (uint256 positionRewards) {
        return getPositionRewards(positionId, owner, rate, positionValue, lockingDuration);
    }

    /**
     * @inheritdoc ITermRewardsModule
     */
    function getTerm(uint256 positionId) public view returns (uint256 term) {
        return stakedPositions[positionId].rewardsTimestamp;
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Compute the multiplier
     *      Method is free to be overriden by child contracts
     * @custom:param PositionId positionId ID of the staked position
     * @custom:param owner Owner of the staked position
     * @custom:param rate Rate of the underlying position in pool token decimals
     * @custom:param value Value of the underlying position in pool token decimals
     * @param lockingDuration Duration of the locking in seconds
     * @return multiplier Computed multiplier in RAY
     */
    function computeMultiplier(
        uint256,
        address,
        uint256,
        uint256,
        uint256 lockingDuration
    ) internal view virtual returns (uint256 multiplier) {
        uint256 minLockingDuration = RewardsManager(REWARDS_MANAGER).minLockingDuration();
        uint256 maxLockingDuration = RewardsManager(REWARDS_MANAGER).maxLockingDuration();
        return
            baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
    }

    /*//////////////////////////////////////////////////////////////
                           PRIVATE METHODS
    //////////////////////////////////////////////////////////////*/

    function getPositionRewards(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    ) private view returns (uint256) {
        uint256 multiplier = computeMultiplier(positionId, owner, rate, positionValue, lockingDuration);

        uint256 positionRewards = (positionValue.mul(distributionRate * lockingDuration, POOL_TOKEN_ONE) * multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        uint256 contractBalance = TOKEN.balanceOf(address(this));

        if (pendingRewards + positionRewards > contractBalance) {
            return contractBalance - pendingRewards;
        }
        return positionRewards;
    }

    function validateMultipliers(uint256 _baseMultiplier, uint256 _maxMultiplier) private pure {
        if (_baseMultiplier < RAY) revert INVALID_BASE_MULTIPLIER_TOO_LOW(_baseMultiplier, RAY);
        if (_maxMultiplier < _baseMultiplier) revert INVALID_TOO_LOW_MAX_MULTIPLIER(_baseMultiplier, _maxMultiplier);
    }

    function registerRewards(uint256 positionId, uint256 lockingDuration, uint256 positionRewards) private {
        StakedPosition storage stakedPosition = stakedPositions[positionId];
        stakedPosition.rewardsTimestamp = block.timestamp + lockingDuration;
        stakedPosition.unlockedRewards += stakedPosition.rewards;
        stakedPosition.rewards = positionRewards;

        pendingRewards += positionRewards;
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Implementation of the method according to RewardsModule specifications
     */
    function transferUnallocatedRewards(address unallocatedRewardsRecipient) internal override returns (uint256) {
        uint256 contractBalance = TOKEN.balanceOf(address(this));

        uint256 unallocatedRewards = contractBalance - pendingRewards;
        if (unallocatedRewards > 0) {
            TOKEN.safeTransfer(unallocatedRewardsRecipient, unallocatedRewards);
        }
        return unallocatedRewards;
    }
}
