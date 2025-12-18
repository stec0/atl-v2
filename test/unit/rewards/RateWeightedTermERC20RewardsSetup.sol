// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './RCLRewardsManagerSetup.sol';
import '../../../src/common/rewards/modules/RateWeightedTermERC20Rewards.sol';
import '../mocks/FreeERC20.sol';

contract RateWeightedTermERC20RewardsSetup is RCLRewardsManagerSetup {
    event PositionStaked(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration,
        uint256 positionRewards
    );
    event PositionUnstaked(uint256 indexed positionId, address indexed owner, uint256 positionRewards);
    event RewardsClaimed(uint256 indexed positionId, address indexed owner, uint256 positionRewards);
    event DistributionRateUpdated(uint256 distributionRate);
    event MultipliersUpdated(uint256 baseMultiplier, uint256 maxMultiplier);
    event MaxRateUpdated(uint256 maxRate);

    RateWeightedTermERC20Rewards termRewards;
    FreeERC20 token;
    uint256 distributionRate;
    uint256 baseMultiplier;
    uint256 maxMultiplier;
    uint256 maxRate;
    uint256 ONE;
    uint256 POOL_TOKEN_ONE;

    function setUp() public virtual override {
        super.setUp();

        vm.startPrank(deployer);
        token = new FreeERC20();
        token.setDecimals(getRewardsTokenDecimals());
        vm.label(address(token), 'ERC20 Token Contract');
        ONE = 10 ** token.decimals();
        POOL_TOKEN_ONE = rewardsManager.POSITION_MANAGER().ONE();

        distributionRate = ((1 * ONE) * SECONDS_PER_YEAR) / 7 days / 1000000;
        baseMultiplier = RAY;
        maxMultiplier = RAY + RAY / 2;
        maxRate = ONE / 10;
        termRewards = new RateWeightedTermERC20Rewards(
            address(rewardsManager),
            address(token),
            distributionRate,
            baseMultiplier,
            maxMultiplier,
            maxRate
        );
        vm.label(address(termRewards), 'Rate Weighted Term ERC20 Rewards Module Contract');
        vm.stopPrank();

        vm.prank(governance);
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});
    }

    function assertTermRewardsMetadata(
        uint256 positionId,
        uint256 rewardsTimestamp,
        uint256 rewards,
        uint256 unlockedRewards
    ) internal {
        (uint256 actualRewardsTimestamp, uint256 actualRewards, uint256 actualUnlockedRewards) = termRewards
            .stakedPositions(positionId);
        assertEq(actualRewardsTimestamp, rewardsTimestamp);
        assertEq(actualRewards, rewards);
        assertEq(actualUnlockedRewards, unlockedRewards);
    }
}
