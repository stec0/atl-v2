// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'forge-std/Vm.sol';

import '../../utils/EnvGetter.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/common/rewards/modules/interfaces/IRewardsModule.sol';
import '../../../src/products/RevolvingCreditLines/RCLRewardsManager.sol';
import '../mocks/MockRCLPositionManager.sol';
import '../mocks/FreeERC20.sol';

contract RCLRewardsManagerSetup is EnvGetter {
    // Rewards Manager events
    event PositionStaked(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    );
    event StakeUpdated(
        uint256 indexed positionId,
        address indexed owner,
        uint256 rate,
        uint256 positionValue,
        uint256 lockingDuration
    );
    event PositionUnstaked(uint256 indexed positionId, address indexed owner);
    event RewardsClaimed(uint256 indexed positionId, address indexed owner);
    event DisabledModuleRewardsClaimed(uint256 indexed positionId, address indexed owner, address indexed module);
    event LockingDurationLimitsUpdated(uint256 minLockingDuration, uint256 maxLockingDuration);
    event MinPositionValueUpdated(uint256 minPositionValue);
    event DeltaOptOutLockingDurationUpdated(uint256 deltaOptOutLockingDuration);
    event ModuleAdded(address indexed module, bool indexed asContinuous);
    event RewardsManagerDisabled(address unallocatedRewardsRecipient);

    address governance = address(uint160(uint256(keccak256('GOVERNANCE'))));
    address deployer = address(uint160(uint256(keccak256('DEPLOYER'))));
    address lender = address(uint160(uint256(keccak256('LENDER'))));
    address unallocatedRewardsRecipient = address(uint160(uint256(keccak256('UNALLOCATED_REWARDS_RECIPIENT'))));

    uint256 minPositionValue;
    uint256 maxPositionValue;
    uint256 UNDERLYING_TOKEN_ONE;

    uint256 minLockingDuration;
    uint256 maxLockingDuration;
    uint256 deltaOptOutLockingDuration;

    MockRCLPositionManager positionManager;
    CentralRolesManager rolesManager;

    RCLRewardsManager rewardsManager;
    FreeERC20 underlyingToken;

    uint256 internal constant SECONDS_PER_YEAR = 365 days;
    uint256 internal constant WAD = 1e18;
    uint256 constant RAY = 1e27;

    string instanceId;

    function setUp() public virtual {
        vm.label(governance, 'governance');
        vm.label(deployer, 'deployer');
        vm.label(lender, 'lender');

        vm.startPrank(deployer);

        instanceId = 'BorrowerA+BL';

        underlyingToken = new FreeERC20();
        underlyingToken.setDecimals(getTokenDecimals());
        rolesManager = new CentralRolesManager(governance);
        positionManager = new MockRCLPositionManager(address(underlyingToken), address(rolesManager));
        vm.label(address(positionManager), 'Position Manager Contract');

        UNDERLYING_TOKEN_ONE = 10 ** underlyingToken.decimals();
        minPositionValue = 10 * UNDERLYING_TOKEN_ONE;
        // Position value is not allowed to cross the following limit due to implementation of fixed point math library
        // This higher limit is accepted as extremely unlikely to be reached
        maxPositionValue = 10 ** 9 * UNDERLYING_TOKEN_ONE;

        minLockingDuration = 1 days;
        maxLockingDuration = 30 days;
        deltaOptOutLockingDuration = 1 hours;

        rewardsManager = new RCLRewardsManager(
            address(positionManager),
            minPositionValue,
            minLockingDuration,
            maxLockingDuration,
            deltaOptOutLockingDuration,
            'name',
            'symbol'
        );
        vm.label(address(rewardsManager), 'Rewards Manager Contract');

        vm.stopPrank();

        vm.startPrank(governance);
        rolesManager.linkContractToPool(address(rewardsManager), instanceId);
        rolesManager.togglePoolSpecificLender(instanceId);
        rolesManager.toggleRestrictionsForPool(instanceId);
        vm.stopPrank();
    }

    function assertIncreasingAmountsEquality(uint256 actualAmount, uint256 expectedAmount, uint256 maxDelta) internal {
        assertApproxEqAbs(actualAmount, expectedAmount, maxDelta);
        assertTrue(actualAmount <= expectedAmount);
    }

    function assertDecreasingAmountsEquality(uint256 actualAmount, uint256 expectedAmount, uint256 maxDelta) internal {
        assertApproxEqAbs(actualAmount, expectedAmount, maxDelta);
        assertTrue(actualAmount >= expectedAmount);
    }

    function assertActiveModule(address module, uint256 index, bool isContinuous) internal {
        assert(rewardsManager.addedModules(module));
        if (isContinuous) {
            assertEq(rewardsManager.continuousRewardsModules(index), module);
        } else {
            assertEq(rewardsManager.termRewardsModules(index), module);
        }
    }
}
