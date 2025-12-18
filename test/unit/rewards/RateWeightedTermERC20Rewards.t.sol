// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './RateWeightedTermERC20RewardsSetup.sol';

contract RateWeightedTermERC20RewardsTest is RateWeightedTermERC20RewardsSetup {
    function setUp() public override {
        super.setUp();
    }

    function testUpdateMaxRateNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        termRewards.updateMaxRate(ONE / 2);
    }

    function testUpdateMaxRate() public {
        vm.prank(governance);

        vm.expectEmit(false, false, false, true);
        emit MaxRateUpdated(ONE / 2);
        termRewards.updateMaxRate(ONE / 2);

        assertEq(termRewards.maxRate(), ONE / 2);
    }

    function testStakeWithRateHigherThanMaxRate(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: maxRate + ONE / 100, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;

        uint256 expectedPositionRewards = (positionValue * distributionRate * lockingDuration) /
            SECONDS_PER_YEAR /
            POOL_TOKEN_ONE;

        assertEq(
            termRewards.estimateRewards(positionId, lender, maxRate + ONE / 100, positionValue, lockingDuration),
            expectedPositionRewards
        );

        vm.expectEmit(true, true, true, true);
        emit PositionStaked(
            positionId,
            lender,
            maxRate + ONE / 100,
            positionValue,
            lockingDuration,
            expectedPositionRewards
        );
        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: block.timestamp + lockingDuration,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });
    }

    function testStakeWithRateLowerThanMaxRate(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: maxRate / 2, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        // @dev Factor 2 is given by (maxRate - rate) / maxRate with rate = maxRate / 2
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration) /
            2;
        uint256 expectedPositionRewards = (positionValue * distributionRate * lockingDuration * multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier /
            POOL_TOKEN_ONE;

        assertEq(
            termRewards.estimateRewards(positionId, lender, maxRate / 2, positionValue, lockingDuration),
            expectedPositionRewards
        );

        vm.expectEmit(true, true, true, true);
        emit PositionStaked(positionId, lender, maxRate / 2, positionValue, lockingDuration, expectedPositionRewards);
        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: block.timestamp + lockingDuration,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });
    }
}
