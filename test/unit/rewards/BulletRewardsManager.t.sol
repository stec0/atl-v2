// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/common/rewards/RewardsManager.sol';
import '../../../src/common/rewards/IRewardsManager.sol';
import './BulletRewardsManagerSetup.sol';

contract BulletRewardsManagerTest is BulletRewardsManagerSetup {
    function setUp() public override {
        vm.label(address(this), 'BulletRewardsManagerTest');
        super.setUp();
    }

    function testStakeWithBookBuildingPhaseOverRevert(uint256 positionValue) public {
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(0);

        vm.expectRevert(ILoanRewardsManager.BOOK_BUILDING_PHASE_OVER.selector);
        vm.prank(lender);
        rewardsManager.stake(positionId);
    }

    function testBatchStakeWithBookBuildingPhaseOverRevert(uint256 positionValue) public {
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(0);

        uint256[] memory positionIds = new uint256[](1);
        positionIds[0] = 1;
        vm.expectRevert(ILoanRewardsManager.BOOK_BUILDING_PHASE_OVER.selector);
        vm.prank(lender);
        rewardsManager.batchStake(positionIds);
    }

    function testStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, positionValue, 1 hours + positionManager.LOAN_DURATION());
        rewardsManager.stake(positionId);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(positionId), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(positionId), lender);
    }

    function testBatchStake() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(1, lender, 5, minPositionValue, 1 hours + positionManager.LOAN_DURATION());
        vm.expectEmit(true, true, false, true);
        emit PositionStaked(2, lender, 6, minPositionValue, 1 hours + positionManager.LOAN_DURATION());
        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;
        rewardsManager.batchStake(positionIds);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(1), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(1), lender);
        assertEq(positionManager.ownerOf(2), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(2), lender);
    }

    function testUpdateStakeWithBookBuildingPhaseOverRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId);
        vm.stopPrank();

        skip(1 hours + 1);

        vm.expectRevert(ILoanRewardsManager.BOOK_BUILDING_PHASE_OVER.selector);
        vm.prank(lender);
        rewardsManager.updateStake(positionId);
    }

    function testBatchUpdateStakeWithBookBuildingPhaseOverRevert() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.batchStake(positionIds);
        vm.stopPrank();

        skip(1 hours + 1);

        vm.expectRevert(ILoanRewardsManager.BOOK_BUILDING_PHASE_OVER.selector);
        vm.prank(lender);
        rewardsManager.batchUpdateStake(positionIds);
    }

    function testUpdateStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId);
        vm.stopPrank();

        uint256 delta = 3;
        skip(1 hours - delta);

        vm.expectEmit(true, true, true, true);
        emit StakeUpdated(positionId, lender, 5, positionValue, delta + positionManager.LOAN_DURATION());
        vm.prank(lender);
        rewardsManager.updateStake(positionId);
    }

    function testBatchUpdateStake() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        positionManager.updateBookBuildingPhaseEndTimestamp(block.timestamp + 1 hours);

        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.batchStake(positionIds);
        vm.stopPrank();

        uint256 delta = 3;
        skip(1 hours - delta);

        vm.expectEmit(true, true, true, true);
        emit StakeUpdated(1, lender, 5, minPositionValue, delta + positionManager.LOAN_DURATION());
        vm.expectEmit(true, true, true, true);
        emit StakeUpdated(2, lender, 6, minPositionValue, delta + positionManager.LOAN_DURATION());
        vm.prank(lender);
        rewardsManager.batchUpdateStake(positionIds);
    }
}
