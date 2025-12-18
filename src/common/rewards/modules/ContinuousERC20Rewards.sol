// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import './interfaces/IContinuousERC20Rewards.sol';
import '../../../libraries/FixedPointMathLib.sol';
import './RewardsModule.sol';

/**
 * @title ContinuousERC20Rewards
 * @author Atlendis Labs
 * @notice Implementation of the IContinuousERC20Rewards
 * @dev The earnings per deposit is defined in RAY
 *      It is updated at each rewards collection according to the following formula:
 *          earningsPerDeposit = previous earnings per deposit + newly generated rewards / totalDeposits
 *      The rewards of a position are computed as follows:
 *          positionRewards = positionDeposit * (current earnings per deposit - earnings per deposit at staking time)
 */
contract ContinuousERC20Rewards is IContinuousERC20Rewards, RewardsModule {
    /*//////////////////////////////////////////////////////////////
                              LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using SafeERC20 for ERC20;
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                               STRUCTS
    //////////////////////////////////////////////////////////////*/
    struct StakedPosition {
        // Value of the position at staking time in pool token decimals
        uint256 positionValue;
        // Value of the earnings per deposit at staking time in RAY
        uint256 startEarningsPerDeposit;
    }

    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 private constant SECONDS_PER_YEAR = 365 days;

    // Rewards token
    ERC20 public immutable TOKEN;

    // Amount of rewards that is released per year in rewards token precision
    uint256 public distributedAmountPerYear;
    // Total amount of staked position deposits in pool token decimals
    uint256 public deposits;
    // Allocated rewards that have not been distributed yet in rewards token decimals
    uint256 public pendingRewards;
    // Earnings per deposit in RAY
    uint256 public earningsPerDeposit;
    // Timestamp of the last rewards collection
    uint256 public lastUpdateTimestamp;

    uint256 constant RAY = 1e27;

    // position ID -> staked position liquid staking
    mapping(uint256 => StakedPosition) public stakedPositions;

    /*//////////////////////////////////////////////////////////////
                             CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev constructor
     * @param rewardsManager Address of the rewards manager contract
     * @param token Address of the ERC20 token contract
     * @param _distributedAmountPerYear Amount of rewards that is released per year in rewards token decimals
     */
    constructor(
        address rewardsManager,
        address token,
        uint256 _distributedAmountPerYear
    ) RewardsModule(rewardsManager) {
        if (_distributedAmountPerYear == 0) revert INVALID_ZERO_RATE();
        distributedAmountPerYear = _distributedAmountPerYear;
        TOKEN = ERC20(token);
    }

    /*//////////////////////////////////////////////////////////////
                          GOVERNANCE METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IContinuousERC20Rewards
     */
    function updateDistributedAmountPerYear(uint256 _distributedAmountPerYear) public onlyGovernance rewardsCollector {
        if (_distributedAmountPerYear == 0) revert INVALID_ZERO_RATE();
        distributedAmountPerYear = _distributedAmountPerYear;

        emit DistributedAmountPerYearUpdated(_distributedAmountPerYear);
    }

    /**
     * @inheritdoc IContinuousERC20Rewards
     */
    function empty(address recipient) public onlyGovernance rewardsCollector {
        uint256 transferredAmount = transferUnallocatedRewards(recipient);
        emit Emptied(recipient, transferredAmount);
    }

    /*//////////////////////////////////////////////////////////////
                            PUBLIC METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IContinuousRewardsModule
     */
    function stake(
        uint256 positionId,
        address owner,
        uint256 rate,
        uint256 positionValue
    ) public onlyRewardsManager rewardsCollector {
        StakedPosition storage stakedPosition = stakedPositions[positionId];
        if (isStaked(positionId)) return;

        stakedPosition.positionValue = positionValue;
        stakedPosition.startEarningsPerDeposit = earningsPerDeposit;
        deposits += positionValue;

        emit PositionStaked(positionId, owner, rate, positionValue);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function unstake(uint256 positionId, address owner) public onlyRewardsManager rewardsCollector {
        StakedPosition memory stakedPosition = stakedPositions[positionId];

        uint256 positionRewards = stakedPosition.positionValue.mul(
            earningsPerDeposit - stakedPosition.startEarningsPerDeposit,
            RAY
        );

        deposits -= stakedPosition.positionValue;
        pendingRewards -= positionRewards;

        delete stakedPositions[positionId];

        if (positionRewards > 0) {
            TOKEN.safeTransfer(owner, positionRewards);
        }

        emit PositionUnstaked(positionId, owner, positionRewards);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function claimRewards(uint256 positionId, address owner) public onlyRewardsManager rewardsCollector {
        StakedPosition storage stakedPosition = stakedPositions[positionId];

        uint256 positionRewards = stakedPosition.positionValue.mul(
            earningsPerDeposit - stakedPosition.startEarningsPerDeposit,
            RAY
        );

        pendingRewards -= positionRewards;
        stakedPosition.startEarningsPerDeposit = earningsPerDeposit;

        if (positionRewards > 0) {
            TOKEN.safeTransfer(owner, positionRewards);
        }

        emit RewardsClaimed(positionId, owner, positionRewards);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function collectRewards() public override(IRewardsModule, RewardsModule) {
        if (disabled) return;

        if (deposits == 0) {
            lastUpdateTimestamp = block.timestamp;
            return;
        }
        uint256 maximumRewardsSinceLastUpdate = (distributedAmountPerYear * (block.timestamp - lastUpdateTimestamp)) /
            SECONDS_PER_YEAR;

        if (maximumRewardsSinceLastUpdate == 0) {
            return;
        }

        uint256 contractBalance = TOKEN.balanceOf(address(this));
        uint256 rewardsSinceLastUpdate = pendingRewards + maximumRewardsSinceLastUpdate <= contractBalance
            ? maximumRewardsSinceLastUpdate
            : contractBalance - pendingRewards;

        earningsPerDeposit += rewardsSinceLastUpdate.div(deposits, RAY);
        pendingRewards += rewardsSinceLastUpdate;
        lastUpdateTimestamp = block.timestamp;

        emit RewardsCollected(pendingRewards, earningsPerDeposit);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function isStaked(uint256 positionId) public view override returns (bool) {
        return stakedPositions[positionId].positionValue > 0;
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function getRewards(uint256 positionId) public view returns (uint256 positionRewards) {
        StakedPosition memory stakedPosition = stakedPositions[positionId];

        if (deposits == 0) return 0;

        uint256 maximumRewardsSinceLastUpdate = (distributedAmountPerYear * (block.timestamp - lastUpdateTimestamp)) /
            SECONDS_PER_YEAR;

        uint256 contractBalance = TOKEN.balanceOf(address(this));
        uint256 rewardsSinceLastUpdate = pendingRewards + maximumRewardsSinceLastUpdate <= contractBalance
            ? maximumRewardsSinceLastUpdate
            : contractBalance - pendingRewards;

        uint256 currentEarningsPerDeposit = earningsPerDeposit + rewardsSinceLastUpdate.div(deposits, RAY);

        positionRewards = stakedPosition.positionValue.mul(
            currentEarningsPerDeposit - stakedPosition.startEarningsPerDeposit,
            RAY
        );

        return positionRewards;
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
