// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './RCLRewardsManagerSetup.sol';
import '../../../src/common/rewards/modules/ContinuousERC20Rewards.sol';
import '../mocks/FreeERC20.sol';

contract ContinuousERC20RewardsSetup is RCLRewardsManagerSetup {
    event PositionStaked(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue);
    event PositionUnstaked(uint256 indexed positionId, address indexed owner, uint256 positionRewards);
    event RewardsClaimed(uint256 indexed positionId, address indexed owner, uint256 positionRewards);
    event RewardsCollected(uint256 pendingRewards, uint256 earningsPerDeposit);
    event DistributedAmountPerYearUpdated(uint256 distributedAmountPerYear);
    event Emptied(address recipient, uint256 amount);

    ContinuousERC20Rewards continuousERC20Rewards;
    FreeERC20 token;
    uint256 distributedAmountPerYear;
    uint256 ONE;

    function setUp() public virtual override {
        super.setUp();

        vm.startPrank(deployer);
        token = new FreeERC20();
        token.setDecimals(getRewardsTokenDecimals());
        vm.label(address(token), 'ERC20 Token Contract');
        ONE = 10 ** token.decimals();

        distributedAmountPerYear = 365 * (100 * ONE);
        continuousERC20Rewards = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            distributedAmountPerYear
        );
        vm.label(address(continuousERC20Rewards), 'Continuous ERC20 Rewards Module Contract');
        vm.stopPrank();

        vm.prank(governance);
        rewardsManager.addModule({module: address(continuousERC20Rewards), asContinuous: true});
    }

    function assertContinuousERC20RewardsMetadata(
        uint256 positionId,
        uint256 positionValue,
        uint256 startEarningPerDeposit
    ) internal {
        (uint256 actualPositionValue, uint256 actualStartEaningPerDeposit) = continuousERC20Rewards.stakedPositions(
            positionId
        );
        assertEq(actualPositionValue, positionValue);
        assertEq(actualStartEaningPerDeposit, startEarningPerDeposit);
    }
}
