// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/common/rewards/IRewardsManager.sol';
import '../../../src/common/rewards/RewardsManager.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import './RCLRewardsManagerSetup.sol';

contract RewardsManagerDeploymentTest is DSTest {
    StdStorage internal stdstore;
    Vm vm = Vm(HEVM_ADDRESS);
    MockRCLPositionManager positionManager;

    function setUp() public virtual {
        FreeERC20 underlyingToken = new FreeERC20();
        CentralRolesManager rolesManager = new CentralRolesManager(address(1));
        positionManager = new MockRCLPositionManager(address(underlyingToken), address(rolesManager));
    }

    function testDeployRewardsManagerWithZeroMinValueNotAllowedRevert() public {
        vm.expectRevert(IRewardsManager.INVALID_ZERO_MIN_POSITION_VALUE.selector);
        new RCLRewardsManager(address(positionManager), 0, 1, 2, 1 hours, 'name', 'symbol');
    }

    function testDeployRewardsManagerWithZeroMinLockingDurationRevert() public {
        vm.expectRevert(IRewardsManager.INVALID_ZERO_MIN_LOCKING_DURATION.selector);
        new RCLRewardsManager(address(positionManager), 1, 0, 1 days, 1 hours, 'name', 'symbol');
    }

    function testDeployRewardsManagerWithMaxLockingDurationTooLowRevert() public {
        vm.expectRevert(
            abi.encodeWithSelector(IRewardsManager.INVALID_TOO_LOW_MAX_LOCKING_DURATION.selector, 1 days, 1 days - 1)
        );
        new RCLRewardsManager(address(positionManager), 1, 1 days, 1 days - 1, 1 hours, 'name', 'symbol');
    }
}

contract RewardsManagerTest is RCLRewardsManagerSetup {
    function setUp() public override {
        vm.label(address(this), 'RewardsManagerTest');
        super.setUp();
    }

    function testStakeNotOwnedPositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        address owner = address(1);
        positionManager.mint({id: 1, rate: 5, value: positionValue, to: owner});

        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.UNAUTHORIZED.selector, lender, owner));
        vm.prank(lender);
        rewardsManager.stake(1, minLockingDuration);
    }

    function testStakeTooLowLockingDurationRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.expectRevert(
            abi.encodeWithSelector(
                IRewardsManager.INVALID_LOCKING_DURATION.selector,
                minLockingDuration,
                maxLockingDuration,
                minLockingDuration - 1
            )
        );
        vm.prank(lender);
        rewardsManager.stake(1, minLockingDuration - 1);
    }

    function testStakeWithDisabledRewardsManagerRevert() public {
        uint256 positionValue = minPositionValue;

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.prank(governance);
        rewardsManager.disable(unallocatedRewardsRecipient);

        vm.expectRevert(IRewardsManager.DISABLED_REWARDS_MANAGER.selector);
        vm.prank(lender);
        rewardsManager.stake(positionId, minLockingDuration);
    }

    function testStakeTooHighLockingDurationRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.expectRevert(
            abi.encodeWithSelector(
                IRewardsManager.INVALID_LOCKING_DURATION.selector,
                minLockingDuration,
                maxLockingDuration,
                maxLockingDuration + 1
            )
        );
        vm.prank(lender);
        rewardsManager.stake(1, maxLockingDuration + 1);
    }

    function testStakeTooLowValuePositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, 0, minPositionValue - 1);
        positionManager.mint({id: 1, rate: 5, value: positionValue, to: lender});

        vm.expectRevert(
            abi.encodeWithSelector(IRewardsManager.POSITION_VALUE_TOO_LOW.selector, positionValue, minPositionValue)
        );
        vm.prank(lender);
        rewardsManager.stake(1, minLockingDuration);
    }

    function testStakeUnavailablePositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        positionManager.mint({id: 1, rate: 5, value: positionValue, to: lender});

        positionManager.updateStatus(1, PositionStatus.UNAVAILABLE);

        vm.expectRevert(IRewardsManager.POSITION_UNAVAILABLE.selector);
        vm.prank(lender);
        rewardsManager.stake(1, minLockingDuration);
    }

    function testStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, positionValue, minLockingDuration);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(positionId), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(positionId), lender);
    }

    function testBatchStake() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(1, lender, 5, minPositionValue, minLockingDuration);
        vm.expectEmit(true, true, false, true);
        emit PositionStaked(2, lender, 6, minPositionValue, minLockingDuration);
        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;
        rewardsManager.batchStake(positionIds, minLockingDuration);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(1), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(1), lender);
        assertEq(positionManager.ownerOf(2), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(2), lender);
    }

    function testUnstakeNotOwnedStakedPositionRevert(uint256 positionValue) public {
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
        rewardsManager.unstake(positionId);
    }

    function testSuccessfulUnstake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(positionId, lender);
        rewardsManager.unstake(positionId);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(positionId), lender);
        vm.expectRevert('ERC721: owner query for nonexistent token');
        rewardsManager.ownerOf(positionId);
    }

    function testBatchUnstake() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.batchStake(positionIds, minLockingDuration);

        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(1, lender);
        vm.expectEmit(true, true, false, true);
        emit PositionUnstaked(2, lender);
        rewardsManager.batchUnstake(positionIds);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(1), lender);
        vm.expectRevert('ERC721: owner query for nonexistent token');
        rewardsManager.ownerOf(1);
        assertEq(positionManager.ownerOf(2), lender);
        vm.expectRevert('ERC721: owner query for nonexistent token');
        rewardsManager.ownerOf(2);
    }

    function testClaimRewardsNotOwnedStakedPositionRevert(uint256 positionValue) public {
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
        rewardsManager.claimRewards(positionId);
    }

    function testClaimRewards(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        vm.expectEmit(true, true, false, false);
        emit RewardsClaimed(positionId, lender);
        rewardsManager.claimRewards(positionId);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(positionId), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(positionId), lender);
    }

    function testBatchClaimRewards() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.batchStake(positionIds, minLockingDuration);

        vm.expectEmit(true, true, false, true);
        emit RewardsClaimed(1, lender);
        vm.expectEmit(true, true, false, true);
        emit RewardsClaimed(2, lender);
        rewardsManager.batchClaimRewards(positionIds);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(1), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(1), lender);
        assertEq(positionManager.ownerOf(2), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(2), lender);
    }

    function testUpdateStakeNotOwnedStakedPositionRevert(uint256 positionValue) public {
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
        rewardsManager.updateStake(positionId, 0);
    }

    function testUpdateStakeUnavailablePositionRevert(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});
        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        positionManager.updateStatus(positionId, PositionStatus.UNAVAILABLE);

        vm.expectRevert(IRewardsManager.POSITION_UNAVAILABLE.selector);
        vm.prank(lender);
        rewardsManager.updateStake(positionId, minLockingDuration);
    }

    function testUpdateStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        uint256 newPositionValue = 2 * positionValue;
        positionManager.update({id: positionId, rate: 6, value: newPositionValue});

        vm.expectEmit(true, true, false, true);
        emit StakeUpdated(positionId, lender, 6, newPositionValue, 1 days);
        rewardsManager.updateStake(positionId, 1 days);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(positionId), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(positionId), lender);
    }

    function testBatchUpdateStake() public {
        positionManager.mint({id: 1, rate: 5, value: minPositionValue, to: lender});
        positionManager.mint({id: 2, rate: 6, value: minPositionValue, to: lender});

        uint256[] memory positionIds = new uint256[](2);
        positionIds[0] = 1;
        positionIds[1] = 2;

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.batchStake(positionIds, minLockingDuration);

        vm.expectEmit(true, true, false, true);
        emit StakeUpdated(1, lender, 5, minPositionValue, minLockingDuration);
        vm.expectEmit(true, true, false, true);
        emit StakeUpdated(2, lender, 6, minPositionValue, minLockingDuration);
        rewardsManager.batchUpdateStake(positionIds, minLockingDuration);
        vm.stopPrank();

        assertEq(positionManager.ownerOf(1), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(1), lender);
        assertEq(positionManager.ownerOf(2), address(rewardsManager));
        assertEq(rewardsManager.ownerOf(2), lender);
    }

    function testUnableToTransferUnlessOperator() public {
        vm.startPrank(governance);
        rolesManager.linkContractToPool(address(rewardsManager), 'PoolA');
        rolesManager.togglePoolSpecificLender('PoolA');
        rolesManager.toggleRestrictionsForPool('PoolA');
        vm.stopPrank();

        uint256 positionId = 1;

        positionManager.mint({id: positionId, rate: 5, value: minPositionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        assertEq(rewardsManager.ownerOf(positionId), lender);
        assertFalse(rolesManager.isOperator(lender));

        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.ONLY_OPERATOR.selector, lender));
        vm.prank(lender);
        rewardsManager.transferFrom(lender, deployer, positionId);

        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.ONLY_OPERATOR.selector, lender));
        vm.prank(lender);
        rewardsManager.safeTransferFrom(lender, deployer, positionId);

        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.ONLY_OPERATOR.selector, lender));
        vm.prank(lender);
        rewardsManager.safeTransferFrom(lender, deployer, positionId, '');

        bytes32 OPERATOR_ROLE = rolesManager.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManager.grantRole(OPERATOR_ROLE, lender);

        vm.prank(address(rewardsManager));
        assertTrue(rolesManager.isOperator(lender));

        vm.prank(lender);
        rewardsManager.transferFrom(lender, deployer, positionId);

        assertEq(rewardsManager.ownerOf(positionId), deployer);
    }
}
