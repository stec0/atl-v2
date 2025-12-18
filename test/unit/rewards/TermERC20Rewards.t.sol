// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';

import '../../../src/common/rewards/modules/interfaces/ITermRewardsModule.sol';
import '../../../src/common/rewards/modules/interfaces/ITermERC20Rewards.sol';
import './TermERC20RewardsSetup.sol';

contract TermERC20RewardsDeploymentTest is DSTest {
    StdStorage internal stdstore;
    Vm vm = Vm(HEVM_ADDRESS);

    RewardsManager rewardsManager;
    CentralRolesManager rolesManager;
    address governance = address(uint160(uint256(keccak256('GOVERNANCE'))));

    function setUp() public {
        FreeERC20 underlyingToken = new FreeERC20();
        rolesManager = new CentralRolesManager(governance);
        MockRCLPositionManager positionManager = new MockRCLPositionManager(
            address(underlyingToken),
            address(rolesManager)
        );

        rewardsManager = new RCLRewardsManager(
            address(positionManager),
            10e18,
            1 days,
            2 days,
            1 hours,
            'name',
            'symbol'
        );
    }

    uint256 constant RAY = 1e27;

    function testDeployTermRewardsWithZeroRateRevert() public {
        vm.expectRevert(ITermERC20Rewards.INVALID_ZERO_RATE.selector);
        new TermERC20Rewards(address(rewardsManager), address(2), 0, RAY, 2 * RAY);
    }

    function testDeployTermRewardsWithBaseMultiplierTooLowRevert() public {
        vm.expectRevert(
            abi.encodeWithSelector(ITermERC20Rewards.INVALID_BASE_MULTIPLIER_TOO_LOW.selector, RAY - 1, RAY)
        );
        new TermERC20Rewards(address(rewardsManager), address(2), 1, RAY - 1, RAY);
    }

    function testDeployTermRewardsWithMaxMultiplierTooLowRevert() public {
        vm.expectRevert(
            abi.encodeWithSelector(ITermERC20Rewards.INVALID_TOO_LOW_MAX_MULTIPLIER.selector, RAY, RAY - 1)
        );
        new TermERC20Rewards(address(rewardsManager), address(2), 1, RAY, RAY - 1);
    }
}

contract TermERC20RewardsTest is TermERC20RewardsSetup {
    function setUp() public override {
        super.setUp();
    }

    function testSupportsInterface() public {
        assertTrue(IERC165(address(termRewards)).supportsInterface(type(IRewardsModule).interfaceId));
    }

    function testUpdateMultipliersNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        termRewards.updateMultipliers(RAY, RAY + RAY / 2);
    }

    function testUpdateMultipliersWithTooLowBaseMultiplierRevert() public {
        vm.prank(governance);
        vm.expectRevert(
            abi.encodeWithSelector(ITermERC20Rewards.INVALID_BASE_MULTIPLIER_TOO_LOW.selector, RAY - 1, RAY)
        );
        termRewards.updateMultipliers(RAY - 1, RAY + RAY / 2);
    }

    function testUpdateMultipliersWithTooLowMaxMultiplierRevert() public {
        vm.prank(governance);
        vm.expectRevert(
            abi.encodeWithSelector(ITermERC20Rewards.INVALID_TOO_LOW_MAX_MULTIPLIER.selector, 2 * RAY, RAY + RAY / 2)
        );
        termRewards.updateMultipliers(2 * RAY, RAY + RAY / 2);
    }

    function testUpdateMultipliers() public {
        vm.prank(governance);

        vm.expectEmit(false, false, false, true);
        emit MultipliersUpdated(2 * RAY, 2 * RAY + 1);
        termRewards.updateMultipliers(2 * RAY, 2 * RAY + 1);

        assertEq(termRewards.baseMultiplier(), 2 * RAY);
        assertEq(termRewards.maxMultiplier(), 2 * RAY + 1);
    }

    function testUpdateDistributionRateWithZeroValueRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        termRewards.updateDistributionRate(1e16);
    }

    function testUpdateDistributionRateNotFromGovernanceRevert() public {
        vm.prank(governance);
        vm.expectRevert(ITermERC20Rewards.INVALID_ZERO_RATE.selector);
        termRewards.updateDistributionRate(0);
    }

    function testUpdateDistributionRate() public {
        vm.prank(governance);

        uint256 value = 1e17;

        vm.expectEmit(false, false, false, true);
        emit DistributionRateUpdated(value);
        termRewards.updateDistributionRate(value);

        assertEq(termRewards.distributionRate(), value);
    }

    function testStakeWithNotEnoughRewards() public {
        uint256 contractBalance = 10 * ONE;
        uint256 positionValue = (contractBalance * (POOL_TOKEN_ONE * SECONDS_PER_YEAR)) /
            distributionRate /
            minLockingDuration +
            10;

        uint256 expectedPositionRewards = contractBalance;

        token.mint(address(termRewards), contractBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        assertEq(
            termRewards.estimateRewards(positionId, lender, 5, positionValue, minLockingDuration),
            contractBalance
        );

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: block.timestamp + minLockingDuration,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });
    }

    function testStakeWithMinLockingDuration(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 expectedPositionRewards = ((positionValue * distributionRate * minLockingDuration) /
            POOL_TOKEN_ONE /
            SECONDS_PER_YEAR);

        assertEq(
            termRewards.estimateRewards(positionId, lender, 5, positionValue, minLockingDuration),
            expectedPositionRewards
        );

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, positionValue, minLockingDuration, expectedPositionRewards);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: block.timestamp + minLockingDuration,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });
    }

    function testStakeWithoutLock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        rewardsManager.stake(positionId, 0);
        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), 0);

        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});
    }

    function testStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        assertEq(
            termRewards.estimateRewards(positionId, lender, 5, positionValue, lockingDuration),
            expectedPositionRewards
        );

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, positionValue, lockingDuration, expectedPositionRewards);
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

    function testUnstakeBeforeUnlock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;

        rewardsManager.stake(positionId, lockingDuration);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration - 1);

        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(positionId, lender, 0);
        rewardsManager.unstake(positionId);

        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), 0);

        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});

        assertEq(token.balanceOf(lender), 0);
    }

    function testUnstakeAfterUnlock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration + 1);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);

        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(positionId, lender, expectedPositionRewards);
        rewardsManager.unstake(positionId);

        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), 0);

        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});

        assertEq(token.balanceOf(lender), expectedPositionRewards);
    }

    function testClaimRewardsBeforeUnlock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;
        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration - 1);

        rewardsManager.claimRewards(positionId);

        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });

        assertEq(token.balanceOf(lender), 0);

        vm.roll(block.number + 1);
        vm.warp(block.timestamp + 10);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);
    }

    function testClaimRewardsAfterUnlock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration + 1);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);

        vm.expectEmit(true, true, false, true);
        emit RewardsClaimed(positionId, lender, expectedPositionRewards);
        rewardsManager.claimRewards(positionId);

        vm.stopPrank();

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), 0);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: 0,
            unlockedRewards: 0
        });

        assertEq(token.balanceOf(lender), expectedPositionRewards);
    }

    function testConsecutivesClaimRewardsAndUnstake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration + 1);

        rewardsManager.claimRewards(positionId);

        assertEq(termRewards.pendingRewards(), 0);
        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: 0,
            unlockedRewards: 0
        });
        assertEq(token.balanceOf(lender), expectedPositionRewards);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 100);

        rewardsManager.claimRewards(positionId);

        assertEq(termRewards.pendingRewards(), 0);
        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: 0,
            unlockedRewards: 0
        });
        assertEq(token.balanceOf(lender), expectedPositionRewards);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 100);

        rewardsManager.unstake(positionId);

        vm.stopPrank();

        assertEq(termRewards.pendingRewards(), 0);
        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});
        assertEq(token.balanceOf(lender), expectedPositionRewards);
    }

    function testDisable(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        uint256 disableTimestamp = block.timestamp + 1 days;

        vm.roll(block.number + 10);
        vm.warp(disableTimestamp);

        vm.prank(governance);
        rewardsManager.disable(unallocatedRewardsRecipient);

        assert(termRewards.disabled());
        assertEq(termRewards.disabledAt(), disableTimestamp);

        vm.roll(block.number + 20);
        vm.warp(rewardsTimestamp);

        vm.prank(lender);
        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(positionId, lender, expectedPositionRewards);
        rewardsManager.unstake(positionId);

        assertEq(termRewards.pendingRewards(), 0);

        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});

        assertEq(token.balanceOf(lender), expectedPositionRewards);
        assertEq(token.balanceOf(address(termRewards)), 0);
        assertEq(token.balanceOf(unallocatedRewardsRecipient), type(uint256).max - expectedPositionRewards);
    }

    function testUpdateStakeWithPendingLock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 3 days);

        assertEq(termRewards.getRewards(positionId), 0);

        vm.prank(lender);
        rewardsManager.updateStake(positionId, 6 days);

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 3 days);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);
    }

    function testUpdateStakeWithCompletedLock(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), type(uint256).max);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(rewardsTimestamp);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);

        uint256 updatedPositionValue = positionValue + positionValue / 2;
        positionManager.update({id: positionId, rate: 5, value: updatedPositionValue});

        uint256 newLockingDuration = 6 days;
        uint256 newRewardsTimestamp = block.timestamp + newLockingDuration;
        uint256 newMultiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (newLockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 newExpectedPositionRewards = (((updatedPositionValue * distributionRate * newLockingDuration) /
            POOL_TOKEN_ONE) * newMultiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;
        vm.prank(lender);
        rewardsManager.updateStake(positionId, 6 days);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards + newExpectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: newRewardsTimestamp,
            rewards: newExpectedPositionRewards,
            unlockedRewards: expectedPositionRewards
        });

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 1 days);

        assertEq(termRewards.getRewards(positionId), expectedPositionRewards);

        vm.prank(lender);
        rewardsManager.claimRewards(positionId);

        assertEq(termRewards.getRewards(positionId), 0);

        assertEq(termRewards.pendingRewards(), newExpectedPositionRewards);
        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: newRewardsTimestamp,
            rewards: newExpectedPositionRewards,
            unlockedRewards: 0
        });
        assertEq(token.balanceOf(lender), expectedPositionRewards);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 1 days);

        assertEq(termRewards.getRewards(positionId), 0);

        vm.prank(lender);
        rewardsManager.unstake(positionId);

        assertEq(termRewards.pendingRewards(), 0);
        assertTermRewardsMetadata({positionId: positionId, rewardsTimestamp: 0, rewards: 0, unlockedRewards: 0});
        assertEq(token.balanceOf(lender), expectedPositionRewards);

        vm.roll(block.number + 50);
        vm.warp(block.timestamp + 6 days);

        assertEq(termRewards.getRewards(positionId), 0);
    }

    function testUpdateStakeWithNewModule(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(termRewards), 1e13 * ONE);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 lockingDuration = 5 days + 1;
        uint256 rewardsTimestamp = block.timestamp + lockingDuration;

        uint256 baseMultiplier = termRewards.baseMultiplier();
        uint256 multiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 expectedPositionRewards = (((positionValue * distributionRate * lockingDuration) / POOL_TOKEN_ONE) *
            multiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(3 days);

        vm.prank(deployer);
        TermERC20Rewards otherTermRewards = new TermERC20Rewards(
            address(rewardsManager),
            address(token),
            distributionRate,
            baseMultiplier,
            maxMultiplier
        );
        token.mint(address(otherTermRewards), 1e13 * ONE);

        vm.prank(governance);
        rewardsManager.addModule({module: address(otherTermRewards), asContinuous: false});

        uint256 updatedPositionValue = positionValue + positionValue / 2;
        positionManager.update({id: positionId, rate: 5, value: updatedPositionValue});

        uint256 newLockingDuration = 6 days;
        uint256 newRewardsTimestamp = block.timestamp + newLockingDuration;
        uint256 newMultiplier = baseMultiplier +
            ((maxMultiplier - baseMultiplier) * (newLockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);
        uint256 newExpectedPositionRewards = (((updatedPositionValue * distributionRate * newLockingDuration) /
            POOL_TOKEN_ONE) * newMultiplier) /
            SECONDS_PER_YEAR /
            baseMultiplier;

        vm.prank(lender);
        rewardsManager.updateStake(positionId, newLockingDuration);

        assertEq(termRewards.pendingRewards(), expectedPositionRewards);

        assertTermRewardsMetadata({
            positionId: positionId,
            rewardsTimestamp: rewardsTimestamp,
            rewards: expectedPositionRewards,
            unlockedRewards: 0
        });

        assertEq(otherTermRewards.pendingRewards(), newExpectedPositionRewards);
        (uint256 actualRewardsTimestamp, uint256 actualRewards, ) = otherTermRewards.stakedPositions(positionId);
        assertEq(actualRewardsTimestamp, newRewardsTimestamp);
        assertEq(actualRewards, newExpectedPositionRewards);
    }

    function testEmptyFromGovernance(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 initialBalance = 1e9 * ONE;
        token.mint(address(termRewards), initialBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        uint256 expectedPositionRewards = ((positionValue * distributionRate * minLockingDuration) / POOL_TOKEN_ONE) /
            SECONDS_PER_YEAR;

        assertIncreasingAmountsEquality({
            actualAmount: termRewards.estimateRewards(positionId, lender, 5, positionValue, minLockingDuration),
            expectedAmount: expectedPositionRewards,
            maxDelta: 1
        });

        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + minLockingDuration - 1);

        vm.expectEmit(true, true, true, true);
        emit Emptied(deployer, initialBalance - expectedPositionRewards);
        vm.prank(governance);
        termRewards.empty(deployer);

        assertEq(token.balanceOf(deployer), initialBalance - expectedPositionRewards);
        assertEq(token.balanceOf(address(termRewards)), expectedPositionRewards);
        assertEq(token.balanceOf(lender), 0);

        vm.roll(block.number + 5);
        vm.warp(block.timestamp + 1 days);

        vm.prank(lender);
        rewardsManager.unstake(positionId);

        assertEq(token.balanceOf(deployer), initialBalance - expectedPositionRewards);
        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(termRewards)) + expectedPositionRewards,
            expectedAmount: expectedPositionRewards,
            maxDelta: 1
        });
        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedPositionRewards,
            maxDelta: 1
        });
    }

    function testEmptyWhenFullyAllocated() public {
        uint256 positionValue = maxPositionValue;

        uint256 initialBalance = 1 * ONE;
        token.mint(address(termRewards), initialBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, maxLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + maxLockingDuration - 1);

        vm.expectEmit(true, true, true, true);
        emit Emptied(deployer, 0);
        vm.prank(governance);
        termRewards.empty(deployer);

        assertEq(token.balanceOf(deployer), 0);
        assertEq(token.balanceOf(address(termRewards)), initialBalance);
        assertEq(token.balanceOf(lender), 0);

        vm.roll(block.number + 20);
        vm.warp(block.timestamp + 4 days);

        vm.prank(lender);
        rewardsManager.unstake(positionId);

        assertEq(token.balanceOf(deployer), 0);
        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(termRewards)) + initialBalance,
            expectedAmount: initialBalance,
            maxDelta: 1
        });
        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: initialBalance,
            maxDelta: 1
        });
    }
}
