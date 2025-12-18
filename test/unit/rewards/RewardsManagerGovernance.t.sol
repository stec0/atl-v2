// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/common/rewards/RewardsManager.sol';
import '../../../src/common/rewards/IRewardsManager.sol';
import '../../../src/common/rewards/modules/TermERC20Rewards.sol';
import '../../../src/common/rewards/modules/ContinuousERC20Rewards.sol';
import '../../../src/common/roles-manager/interfaces/IManaged.sol';
import '../mocks/FreeERC20.sol';
import './RCLRewardsManagerSetup.sol';

contract RewardsManagerGovernanceTest is RCLRewardsManagerSetup {
    FreeERC20 token;

    function setUp() public override {
        vm.label(address(this), 'RewardsManagerGovernanceTest');
        super.setUp();

        vm.prank(deployer);
        token = new FreeERC20();
        vm.label(address(token), 'ERC20 Token Contract');
    }

    function testUpdateMinPositionValueNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        rewardsManager.updateMinPositionValue(1e18);
    }

    function testUpdateMinPositionValueWithZeroValueRevert() public {
        vm.prank(governance);
        vm.expectRevert(IRewardsManager.INVALID_ZERO_MIN_POSITION_VALUE.selector);
        rewardsManager.updateMinPositionValue(0);
    }

    function testUpdateMinPositionValue() public {
        vm.prank(governance);
        uint256 value = 2e18;
        vm.expectEmit(false, false, false, true);
        emit MinPositionValueUpdated(value);
        rewardsManager.updateMinPositionValue(value);

        assertEq(rewardsManager.minPositionValue(), value);
    }

    function testUpdateLockingDurationLimitsWithZeroMinLockingDurationRevert() public {
        vm.prank(governance);
        vm.expectRevert(IRewardsManager.INVALID_ZERO_MIN_LOCKING_DURATION.selector);
        rewardsManager.updateLockingDurationLimits(0, 1 days);
    }

    function testUpdateLockingDurationLimitsWithMaxLockingDurationTooLowRevert() public {
        vm.prank(governance);
        vm.expectRevert(
            abi.encodeWithSelector(IRewardsManager.INVALID_TOO_LOW_MAX_LOCKING_DURATION.selector, 1 days, 1 days - 1)
        );
        rewardsManager.updateLockingDurationLimits(1 days, 1 days - 1);
    }

    function testUpdateLockingDurationNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        rewardsManager.updateLockingDurationLimits(1 days, 2 days);
    }

    function testUpdateLockingDurationLimitsWithDisabledRewardsManagerRevert() public {
        vm.startPrank(governance);
        rewardsManager.disable(unallocatedRewardsRecipient);
        vm.expectRevert(IRewardsManager.DISABLED_REWARDS_MANAGER.selector);
        rewardsManager.updateLockingDurationLimits(1 days, 2 days);
        vm.stopPrank();
    }

    function testUpdateLockingDurationLimits() public {
        vm.prank(governance);
        vm.expectEmit(false, false, false, true);
        emit LockingDurationLimitsUpdated(1 days, 2 days);
        rewardsManager.updateLockingDurationLimits(1 days, 2 days);

        assertEq(rewardsManager.minLockingDuration(), 1 days);
        assertEq(rewardsManager.maxLockingDuration(), 2 days);
    }

    function testUpdateDeltaOptOutLockingDurationNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        rewardsManager.updateDeltaOptOutLockingDuration(2 hours);
    }

    function testUpdateDeltaOptOutLockingDuration() public {
        vm.prank(governance);
        vm.expectEmit(false, false, false, true);
        emit DeltaOptOutLockingDurationUpdated(2 hours);
        rewardsManager.updateDeltaOptOutLockingDuration(2 hours);
        assertEq(rewardsManager.deltaOptOutLockingDuration(), 2 hours);
    }

    function testAddModuleWrongAddressRevert() public {
        address _wrongModule = address(1);
        vm.mockCall(_wrongModule, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(false));

        vm.startPrank(governance);
        vm.expectRevert(abi.encodeWithSelector(IManaged.WRONG_INPUT.selector));
        rewardsManager.addModule(_wrongModule, true);
    }

    function testAddModuleAlreadyAddedRevert() public {
        vm.startPrank(governance);
        address module = address(123);
        vm.mockCall(module, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(true));
        vm.mockCall(module, abi.encodeWithSelector(IRewardsModule.allowsUpdateRate.selector), abi.encode(true));
        rewardsManager.addModule(module, true);
        vm.expectRevert(abi.encodeWithSelector(IRewardsManager.MODULE_ALREADY_ADDED.selector, module));
        rewardsManager.addModule({module: module, asContinuous: true});
        vm.stopPrank();
    }

    function testAddModuleWithDisabledRewardsManagerRevert() public {
        vm.startPrank(governance);
        address module = address(123);
        rewardsManager.disable(unallocatedRewardsRecipient);
        vm.expectRevert(IRewardsManager.DISABLED_REWARDS_MANAGER.selector);
        rewardsManager.addModule({module: module, asContinuous: true});
        vm.stopPrank();
    }

    function testAddModuleNotFromGovernanceRevert() public {
        vm.startPrank(address(1));
        ContinuousERC20Rewards continuousERC20Rewards0 = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            1
        );

        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        rewardsManager.addModule(address(continuousERC20Rewards0), true);
        vm.stopPrank();
    }

    function testAddContinuousModule() public {
        vm.startPrank(address(1));
        ContinuousERC20Rewards continuousERC20Rewards0 = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            1
        );
        ContinuousERC20Rewards continuousERC20Rewards1 = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            1
        );
        vm.stopPrank();

        vm.startPrank(governance);
        address module0 = address(continuousERC20Rewards0);
        address module1 = address(continuousERC20Rewards1);

        vm.expectEmit(true, true, false, false);
        emit ModuleAdded(module0, true);
        rewardsManager.addModule({module: module0, asContinuous: true});

        assertEq(rewardsManager.continuousRewardsModules(0), module0);
        assertActiveModule({module: module0, index: 0, isContinuous: true});

        vm.expectEmit(true, true, false, false);
        emit ModuleAdded(module1, true);
        rewardsManager.addModule({module: module1, asContinuous: true});

        vm.stopPrank();

        assertEq(rewardsManager.continuousRewardsModules(1), module1);
        assertActiveModule({module: module1, index: 1, isContinuous: true});
    }

    function testAddTermModule() public {
        vm.startPrank(deployer);
        TermERC20Rewards termRewards0 = new TermERC20Rewards(
            address(rewardsManager),
            address(token),
            1,
            RAY,
            RAY + RAY / 2
        );
        TermERC20Rewards termRewards1 = new TermERC20Rewards(
            address(rewardsManager),
            address(token),
            1,
            RAY,
            RAY + RAY / 2
        );
        vm.stopPrank();

        vm.startPrank(governance);
        address module0 = address(termRewards0);
        address module1 = address(termRewards1);

        vm.expectEmit(true, true, false, false);
        emit ModuleAdded(module0, false);
        rewardsManager.addModule({module: module0, asContinuous: false});

        assertEq(rewardsManager.termRewardsModules(0), module0);
        assertActiveModule({module: module0, index: 0, isContinuous: false});

        vm.expectEmit(true, true, false, false);
        emit ModuleAdded(module1, false);
        rewardsManager.addModule({module: module1, asContinuous: false});

        vm.stopPrank();

        assertEq(rewardsManager.termRewardsModules(1), module1);
        assertActiveModule({module: module1, index: 1, isContinuous: false});
    }

    function testDisableWhenAlreadyDisabledRevert() public {
        vm.startPrank(governance);
        rewardsManager.disable(unallocatedRewardsRecipient);
        vm.expectRevert(IRewardsManager.DISABLED_REWARDS_MANAGER.selector);
        rewardsManager.disable(unallocatedRewardsRecipient);
        vm.stopPrank();
    }

    function testDisable() public {
        uint256 disabledTimestamp = block.timestamp + 10;
        vm.warp(disabledTimestamp);

        vm.prank(governance);
        vm.expectEmit(false, false, false, false);
        emit RewardsManagerDisabled(unallocatedRewardsRecipient);
        rewardsManager.disable(unallocatedRewardsRecipient);

        assertTrue(rewardsManager.disabled());
        assertEq(rewardsManager.disabledAt(), disabledTimestamp);
    }
}
