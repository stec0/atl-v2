// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/common/rewards/IRewardsManager.sol';
import '../../../src/common/rewards/modules/RateWeightedTermERC20Rewards.sol';
import '../../../src/common/rewards/modules/TermERC20Rewards.sol';
import '../../../src/common/rewards/modules/ContinuousERC20Rewards.sol';
import '../mocks/FreeERC20.sol';
import './RCLRewardsManagerSetup.sol';

contract RCLRewardsManagerTest is RCLRewardsManagerSetup {
    function setUp() public override {
        vm.label(address(this), 'RewardsManagerTest');
        super.setUp();
    }

    function testUpdatePositionRateNotOwnerOfStakedPositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        address owner = address(1);

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: owner});
        vm.startPrank(owner);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.UNAUTHORIZED.selector, lender, owner));
        vm.prank(lender);
        rewardsManager.updatePositionRate(positionId, 10);
    }

    function testUpdatePositionRateRateTermRewardsModuleRevert(uint256 positionValue) public {
        vm.startPrank(deployer);
        FreeERC20 token = new FreeERC20();
        RateWeightedTermERC20Rewards termRewards = new RateWeightedTermERC20Rewards(
            address(rewardsManager),
            address(token),
            10 ** (token.decimals() - 3),
            RAY,
            RAY + RAY / 2,
            20
        );
        vm.stopPrank();

        vm.prank(governance);
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});

        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.prank(lender);
        vm.expectRevert(IRewardsManager.RATE_UPDATE_NOT_ALLOWED.selector);
        rewardsManager.updatePositionRate(positionId, 10);
    }

    function testUpdatePositionRate(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.prank(lender);
        rewardsManager.updatePositionRate(positionId, 10);

        (, uint256 rate, , ) = positionManager.getPosition(positionId);
        assertEq(rate, 10);
    }

    function testOptOutExitNotOwnerOfStakedPositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        address owner = address(1);

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: owner});
        vm.startPrank(owner);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        positionManager.updateStatus(positionId, PositionStatus.BORROWED);
        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.UNAUTHORIZED.selector, lender, owner));
        vm.prank(lender);
        rewardsManager.optOut(positionId);
    }

    function testOptOutExitNotBorrowedPositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.expectRevert(
            abi.encodeWithSelector(IRewardsManager.POSITION_NOT_BORROWED.selector, PositionStatus.AVAILABLE)
        );
        vm.prank(lender);
        rewardsManager.optOut(positionId);
    }

    function testOptOutExitWithTooLongPendingTermRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        vm.startPrank(deployer);
        FreeERC20 token = new FreeERC20();
        TermERC20Rewards termRewards = new TermERC20Rewards(
            address(rewardsManager),
            address(token),
            10 ** (token.decimals() - 3),
            RAY,
            RAY + RAY / 2
        );
        vm.stopPrank();

        vm.prank(governance);
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});

        token.mint(address(termRewards), 1e10 * 10 ** token.decimals());

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        uint256 lockingDuration = minLockingDuration + 10;
        uint256 term = block.timestamp + lockingDuration;
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        positionManager.updateStatus(positionId, PositionStatus.BORROWED);

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + lockingDuration / 3);

        uint256 timeTillMaturity = lockingDuration / 3;
        positionManager.updateMaturity(block.timestamp + timeTillMaturity);

        vm.expectRevert(
            abi.encodeWithSelector(
                IRewardsManager.TOO_LONG_TERM_PENDING.selector,
                term,
                block.timestamp + timeTillMaturity + deltaOptOutLockingDuration
            )
        );
        vm.prank(lender);
        rewardsManager.optOut(positionId);
    }

    function testOptOutExit(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        vm.startPrank(deployer);
        FreeERC20 token = new FreeERC20();
        TermERC20Rewards termRewards = new TermERC20Rewards(
            address(rewardsManager),
            address(token),
            10 ** (token.decimals() - 3),
            RAY,
            RAY + RAY / 2
        );
        uint256 distributionRate = 365 * (100 * 10 ** token.decimals());
        ContinuousERC20Rewards continuousRewards = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            distributionRate
        );
        vm.stopPrank();

        vm.startPrank(governance);
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});
        rewardsManager.addModule({module: address(continuousRewards), asContinuous: true});
        vm.stopPrank();

        token.mint(address(termRewards), 1e10 * 10 ** token.decimals());
        token.mint(address(continuousRewards), 1e10 * 10 ** token.decimals());

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        uint256 lockingDuration = minLockingDuration + 10;
        uint256 term = block.timestamp + lockingDuration;
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, lockingDuration);
        vm.stopPrank();

        positionManager.updateStatus(positionId, PositionStatus.BORROWED);

        uint256 optOutTimestamp = block.timestamp + lockingDuration / 3;
        uint256 expectedContinuousRewards = ((lockingDuration / 3) * distributionRate) / SECONDS_PER_YEAR;

        vm.roll(block.number + 10);
        vm.warp(optOutTimestamp);

        uint256 timeTillMaturity = lockingDuration + lockingDuration / 2;
        positionManager.updateMaturity(block.timestamp + timeTillMaturity);

        vm.prank(lender);
        rewardsManager.optOut(positionId);

        vm.prank(lender);
        vm.expectRevert(
            abi.encodeWithSelector(IRewardsManager.POSITION_NOT_BORROWED.selector, PositionStatus.UNAVAILABLE)
        );
        rewardsManager.optOut(positionId);

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedContinuousRewards,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousRewards)),
            expectedAmount: 1e10 * 10 ** token.decimals() - expectedContinuousRewards,
            maxDelta: 1
        });

        vm.roll(block.number + 20);
        vm.warp(term);

        vm.prank(lender);
        rewardsManager.unstake(positionId);
        assertTrue(token.balanceOf(lender) > 0);
    }
}
