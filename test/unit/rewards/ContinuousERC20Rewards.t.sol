// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';

import '../../../src/common/rewards/modules/interfaces/IContinuousERC20Rewards.sol';
import './ContinuousERC20RewardsSetup.sol';

contract ContinuousERC20RewardsDeploymentTest is DSTest {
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

    function testDeployContinuousERC20RewardsWithZeroRateRevert() public {
        vm.expectRevert(IContinuousERC20Rewards.INVALID_ZERO_RATE.selector);
        new ContinuousERC20Rewards(address(rewardsManager), address(1), 0);
    }
}

contract ContinuousERC20RewardsTest is ContinuousERC20RewardsSetup {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
    }

    function testSupportsInterface() public {
        assertTrue(IERC165(address(continuousERC20Rewards)).supportsInterface(type(IRewardsModule).interfaceId));
    }

    function testUpdateDistributedAmountPerYearNotFromGovernanceRevert() public {
        vm.prank(deployer);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        continuousERC20Rewards.updateDistributedAmountPerYear(1e16);
    }

    function testUpdateDistributedAmountPerYearWithZeroValueRevert() public {
        vm.prank(governance);
        vm.expectRevert(IContinuousERC20Rewards.INVALID_ZERO_RATE.selector);
        continuousERC20Rewards.updateDistributedAmountPerYear(0);
    }

    function testUpdateDistributedAmountPerYear() public {
        vm.prank(governance);

        uint256 value = 1e17;

        vm.expectEmit(false, false, false, true);
        emit DistributedAmountPerYearUpdated(value);
        continuousERC20Rewards.updateDistributedAmountPerYear(value);

        assertEq(continuousERC20Rewards.distributedAmountPerYear(), value);
    }

    function testStake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, positionValue);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);
        assertEq(continuousERC20Rewards.deposits(), positionValue);
        assertEq(continuousERC20Rewards.pendingRewards(), 0);
        assertEq(continuousERC20Rewards.earningsPerDeposit(), 0);
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        assertContinuousERC20RewardsMetadata({
            positionId: positionId,
            positionValue: positionValue,
            startEarningPerDeposit: 0
        });
    }

    function testUnstake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);

        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        vm.roll(block.number + 100);
        vm.warp(2 days + 1);

        uint256 expectedRewards = (2 days * distributedAmountPerYear) / SECONDS_PER_YEAR;
        assertIncreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.getRewards(positionId),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        vm.expectEmit(true, true, false, false);
        emit PositionUnstaked(positionId, lender, expectedRewards);
        rewardsManager.unstake(positionId);

        vm.stopPrank();

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);

        assertEq(continuousERC20Rewards.deposits(), 0);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        assertContinuousERC20RewardsMetadata({positionId: positionId, positionValue: 0, startEarningPerDeposit: 0});

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)),
            expectedAmount: 1000 * ONE - expectedRewards,
            maxDelta: 1
        });
    }

    function testClaimRewards(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);

        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        uint256 timeDelta = 2 days;
        uint256 unstakeBlockTimestamp = block.timestamp + timeDelta;

        vm.roll(block.number + 100);
        vm.warp(unstakeBlockTimestamp);

        uint256 expectedRewards = (timeDelta * distributedAmountPerYear) / SECONDS_PER_YEAR;

        assertIncreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.getRewards(positionId),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        vm.expectEmit(true, true, false, false);
        emit RewardsClaimed(positionId, lender, expectedRewards);
        rewardsManager.claimRewards(positionId);

        vm.stopPrank();

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);

        assertEq(continuousERC20Rewards.deposits(), positionValue);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), unstakeBlockTimestamp);

        assertContinuousERC20RewardsMetadata({
            positionId: positionId,
            positionValue: positionValue,
            startEarningPerDeposit: expectedRewards.div(positionValue, RAY)
        });

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)),
            expectedAmount: 1000 * ONE - expectedRewards,
            maxDelta: 1
        });
    }

    function testClaimRewardsIntoUnstake(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);

        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        uint256 timeDelta = 2 days;
        uint256 unstakeBlockTimestamp = block.timestamp + timeDelta;

        vm.roll(block.number + 100);
        vm.warp(unstakeBlockTimestamp);

        uint256 expectedRewards = (timeDelta * distributedAmountPerYear) / SECONDS_PER_YEAR;

        assertIncreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.getRewards(positionId),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        vm.expectEmit(true, true, false, false);
        emit RewardsClaimed(positionId, lender, expectedRewards);
        rewardsManager.claimRewards(positionId);
        vm.expectEmit(true, true, false, false);
        emit PositionUnstaked(positionId, lender, 0);
        rewardsManager.unstake(positionId);
        vm.stopPrank();

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);

        assertEq(continuousERC20Rewards.deposits(), 0);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), unstakeBlockTimestamp);

        assertContinuousERC20RewardsMetadata({positionId: positionId, positionValue: 0, startEarningPerDeposit: 0});

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)),
            expectedAmount: 1000 * ONE - expectedRewards,
            maxDelta: 1
        });
    }

    function testEmptyContractBalance(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 initialBalance = 100 * ONE;
        token.mint(address(continuousERC20Rewards), initialBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);

        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);

        vm.roll(block.number + 50);
        // Balance is dry in 1 day
        vm.warp(block.timestamp + 2 days);

        assertIncreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.getRewards(positionId),
            expectedAmount: initialBalance,
            maxDelta: 1
        });

        rewardsManager.unstake(positionId);

        vm.stopPrank();

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);

        assertEq(continuousERC20Rewards.deposits(), 0);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + initialBalance,
            expectedAmount: initialBalance,
            maxDelta: 1
        });
        assertEq(continuousERC20Rewards.earningsPerDeposit(), (100 * ONE).div(positionValue, RAY));
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: initialBalance,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)) + initialBalance,
            expectedAmount: initialBalance,
            maxDelta: 1
        });
    }

    function testSimple(uint256 positionValue1) public {
        positionValue1 = bound(positionValue1, minPositionValue, maxPositionValue);

        uint256 positionValue0 = 100 * UNDERLYING_TOKEN_ONE;

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        address lender0 = address(1234);
        uint256 positionId0 = 1;
        positionManager.mint({id: positionId0, rate: 5, value: positionValue0, to: lender0});

        address lender1 = address(56789);
        uint256 positionId1 = 3;
        positionManager.mint({id: positionId1, rate: 5, value: positionValue1, to: lender1});

        vm.startPrank(lender0);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId0, minLockingDuration);
        vm.stopPrank();

        assertEq(continuousERC20Rewards.deposits(), positionValue0);
        assertEq(continuousERC20Rewards.pendingRewards(), 0);
        assertEq(continuousERC20Rewards.earningsPerDeposit(), 0);
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        vm.roll(block.number + 50);
        vm.warp(block.timestamp + 1 days);

        vm.startPrank(lender1);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId1, minLockingDuration);
        vm.stopPrank();

        assertEq(continuousERC20Rewards.deposits(), positionValue0 + positionValue1);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards(),
            expectedAmount: (1 days * distributedAmountPerYear) / SECONDS_PER_YEAR,
            maxDelta: 1
        });
        assertEq(
            continuousERC20Rewards.earningsPerDeposit(),
            ((1 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0, RAY)
        );
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        vm.roll(block.number + 100);
        vm.warp(block.timestamp + 2 days);

        vm.startPrank(lender1);
        rewardsManager.unstake(positionId1);
        vm.stopPrank();

        uint256 expectedRewards1 = (positionValue1 * ((2 days * distributedAmountPerYear) / SECONDS_PER_YEAR)) /
            (positionValue0 + positionValue1);
        assertEq(continuousERC20Rewards.deposits(), positionValue0);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards(),
            expectedAmount: (3 days * distributedAmountPerYear) / SECONDS_PER_YEAR - expectedRewards1,
            maxDelta: 1
        });
        assertEq(
            continuousERC20Rewards.earningsPerDeposit(),
            ((1 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0, RAY) +
                ((2 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0 + positionValue1, RAY)
        );
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        vm.roll(block.number + 150);
        vm.warp(block.timestamp + 3 days);

        vm.startPrank(lender0);
        rewardsManager.unstake(positionId0);
        vm.stopPrank();

        uint256 expectedRewards0 = (1 days * distributedAmountPerYear) /
            SECONDS_PER_YEAR +
            (positionValue0 * ((2 days * distributedAmountPerYear) / SECONDS_PER_YEAR)) /
            (positionValue0 + positionValue1) +
            (3 days * distributedAmountPerYear) /
            SECONDS_PER_YEAR;
        assertEq(continuousERC20Rewards.deposits(), 0);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + expectedRewards0,
            expectedAmount: expectedRewards0,
            maxDelta: 2
        });
        assertEq(
            continuousERC20Rewards.earningsPerDeposit(),
            ((1 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0, RAY) +
                ((2 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0 + positionValue1, RAY) +
                ((3 days * distributedAmountPerYear) / SECONDS_PER_YEAR).div(positionValue0, RAY)
        );
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender0),
            expectedAmount: expectedRewards0,
            maxDelta: 1
        });
        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender1),
            expectedAmount: expectedRewards1,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)),
            expectedAmount: 1000 * ONE - expectedRewards0 - expectedRewards1,
            maxDelta: 1
        });
    }

    function testDisable(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        token.mint(address(continuousERC20Rewards), 1000000 * ONE);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        uint256 timeDelta = 2 days;
        uint256 disableTimestamp = block.timestamp + timeDelta;
        uint256 expectedRewards = (timeDelta * distributedAmountPerYear) / SECONDS_PER_YEAR;

        vm.roll(block.number + 100);
        vm.warp(disableTimestamp);

        vm.prank(governance);
        rewardsManager.disable(unallocatedRewardsRecipient);

        assert(continuousERC20Rewards.disabled());
        assertEq(continuousERC20Rewards.disabledAt(), disableTimestamp);

        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), disableTimestamp);
        assertEq(continuousERC20Rewards.pendingRewards(), expectedRewards);

        assertEq(continuousERC20Rewards.deposits(), positionValue);
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));

        vm.roll(block.number + 50);
        vm.warp(block.timestamp + 1 days);

        vm.prank(lender);
        vm.expectEmit(true, true, false, false);
        emit PositionUnstaked(positionId, lender, expectedRewards);
        rewardsManager.unstake(positionId);

        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), disableTimestamp);
        assertDecreasingAmountsEquality({
            actualAmount: continuousERC20Rewards.pendingRewards() + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        assertEq(continuousERC20Rewards.deposits(), 0);
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));

        assertContinuousERC20RewardsMetadata({positionId: positionId, positionValue: 0, startEarningPerDeposit: 0});

        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });

        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(unallocatedRewardsRecipient)),
            expectedAmount: 1000000 * ONE - expectedRewards,
            maxDelta: 1
        });
        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)) + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
    }

    function testUpdateStakeWithAlreadyStakedPosition(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 2 days);

        vm.prank(lender);
        rewardsManager.updateStake(positionId, 0);

        uint256 expectedRewards = (2 days * distributedAmountPerYear) / SECONDS_PER_YEAR;
        assertEq(continuousERC20Rewards.deposits(), positionValue);
        assertEq(continuousERC20Rewards.pendingRewards(), expectedRewards);
        assertEq(continuousERC20Rewards.earningsPerDeposit(), expectedRewards.div(positionValue, RAY));
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), block.timestamp);

        assertContinuousERC20RewardsMetadata({
            positionId: positionId,
            positionValue: positionValue,
            startEarningPerDeposit: 0
        });
    }

    function testUpdateStakeWithNewModule(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);
        uint256 positionId = 1;

        token.mint(address(continuousERC20Rewards), 1000 * ONE);

        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 2 days);

        vm.prank(deployer);
        ContinuousERC20Rewards otherContinuousERC20Rewards = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(token),
            distributedAmountPerYear
        );

        vm.prank(governance);
        rewardsManager.addModule({module: address(otherContinuousERC20Rewards), asContinuous: true});

        token.mint(address(otherContinuousERC20Rewards), 1000 * ONE);

        uint256 newPositionValue = positionValue + positionValue / 2;
        positionManager.update({id: positionId, rate: 5, value: newPositionValue});

        vm.expectEmit(true, true, false, true);
        emit PositionStaked(positionId, lender, 5, newPositionValue);
        vm.prank(lender);
        rewardsManager.updateStake(positionId, 0);

        assertEq(otherContinuousERC20Rewards.deposits(), newPositionValue);
        assertEq(otherContinuousERC20Rewards.pendingRewards(), 0);
        assertEq(otherContinuousERC20Rewards.earningsPerDeposit(), 0);

        (uint256 actualPositionValue, uint256 actualStartEaningsPerDeposit) = otherContinuousERC20Rewards
            .stakedPositions(positionId);
        assertEq(actualPositionValue, newPositionValue);
        assertEq(actualStartEaningsPerDeposit, 0);
    }

    function testTimestampNotUpdatedIfNothingToCollect(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 newDistributedAmountPerYear = (ONE * SECONDS_PER_YEAR) / 2 / ONE - 1;
        vm.prank(governance);
        continuousERC20Rewards.updateDistributedAmountPerYear(newDistributedAmountPerYear);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        uint256 startingTimestamp = block.timestamp;
        uint256 nextTimestamp = startingTimestamp + 2;

        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), startingTimestamp);

        // We move forward in time with small time difference in order to not generate any new rewards due to computation precision
        vm.warp(nextTimestamp);
        vm.roll(block.number + 1);

        uint256 generatedRewards = ((2 * newDistributedAmountPerYear) * ONE) / WAD / SECONDS_PER_YEAR;
        assertEq(generatedRewards, 0);

        assertEq(continuousERC20Rewards.getRewards(positionId), 0);
        vm.prank(lender);
        rewardsManager.claimRewards(positionId);

        assertEq(continuousERC20Rewards.deposits(), positionValue);
        assertEq(startingTimestamp + 2, nextTimestamp);
        assertEq(continuousERC20Rewards.lastUpdateTimestamp(), startingTimestamp);
    }

    function testEmptyFromGovernance(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 initialBalance = 1000 * ONE;
        token.mint(address(continuousERC20Rewards), initialBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + 2 days);

        uint256 expectedRewards = (2 days * distributedAmountPerYear) / SECONDS_PER_YEAR;

        vm.expectEmit(true, true, true, true);
        emit Emptied(deployer, initialBalance - expectedRewards);
        vm.prank(governance);
        continuousERC20Rewards.empty(deployer);

        assertEq(token.balanceOf(deployer), initialBalance - expectedRewards);
        assertEq(token.balanceOf(address(continuousERC20Rewards)), expectedRewards);
        assertEq(token.balanceOf(lender), 0);

        vm.roll(block.number + 20);
        vm.warp(block.timestamp + 4 days);

        vm.prank(lender);
        rewardsManager.unstake(positionId);

        assertEq(token.balanceOf(deployer), initialBalance - expectedRewards);
        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)) + expectedRewards,
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
        assertIncreasingAmountsEquality({
            actualAmount: token.balanceOf(lender),
            expectedAmount: expectedRewards,
            maxDelta: 1
        });
    }

    function testEmptyWhenFullyAllocated(uint256 positionValue) public {
        positionValue = bound(positionValue, minPositionValue, maxPositionValue);

        uint256 initialBalance = 100 * ONE;
        token.mint(address(continuousERC20Rewards), initialBalance);

        uint256 positionId = 1;
        positionManager.mint({id: positionId, rate: 5, value: positionValue, to: lender});

        vm.startPrank(lender);
        positionManager.setApprovalForAll(address(rewardsManager), true);
        rewardsManager.stake(positionId, minLockingDuration);
        vm.stopPrank();

        vm.roll(block.number + 1000);
        vm.warp(block.timestamp + 2000 days);

        vm.expectEmit(true, true, true, true);
        emit Emptied(deployer, 0);
        vm.prank(governance);
        continuousERC20Rewards.empty(deployer);

        assertEq(token.balanceOf(deployer), 0);
        assertEq(token.balanceOf(address(continuousERC20Rewards)), initialBalance);
        assertEq(token.balanceOf(lender), 0);

        vm.roll(block.number + 20);
        vm.warp(block.timestamp + 4 days);

        vm.prank(lender);
        rewardsManager.unstake(positionId);

        assertEq(token.balanceOf(deployer), 0);
        assertDecreasingAmountsEquality({
            actualAmount: token.balanceOf(address(continuousERC20Rewards)) + initialBalance,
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
