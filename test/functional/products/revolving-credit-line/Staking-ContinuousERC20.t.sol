// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../src/common/rewards/modules/ContinuousERC20Rewards.sol';
import '../../../../src/products/RevolvingCreditLines/RCLRewardsManager.sol';
import './RevolvingCreditLineDeployment.sol';

contract StakingContinuousERC20 is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 minLockingDuration;
    uint256 maxLockingDuration;
    RCLRewardsManager rewardsManager;

    ContinuousERC20Rewards continuousRewards;
    ERC20 continuousRewardsToken;
    uint256 continuousRewardsTokenOne;
    uint256 continuousRewardsDistributedAmountPerYear;

    struct LenderActionData {
        uint256 rate;
        uint256 depositAmount;
        uint256 initialBalance;
    }
    struct ActionData {
        LenderActionData lenderOne;
        LenderActionData lenderTwo;
        LenderActionData lenderThree;
        LenderActionData lenderFour;
        uint256 borrowerInitialBalance;
        uint256 borrowedAmount;
        uint256 continuousRewardsInitialReserve;
    }

    struct LenderVerificationData {
        uint256 interests;
        uint256 continuousRewardsTokenBalance;
    }
    struct VerificationData {
        uint256 interests;
        LenderVerificationData lenderOne;
        LenderVerificationData lenderTwo;
        LenderVerificationData lenderThree;
        LenderVerificationData lenderFour;
        uint256 totalDepositAmount;
        uint256 distributedRewards;
    }

    ActionData actionData;
    VerificationData verificationData;

    struct ContinuousRewardsLenderTracker {
        uint256 stakedAmount;
        uint256 expectedRewards;
    }
    struct ContinuousRewardsTracker {
        uint256 totalStakedAmount;
        uint256 lastUpdateTimestamp;
        ContinuousRewardsLenderTracker[] lenders;
    }

    ContinuousRewardsTracker continuousRewardsTracker;

    function setUp() public override {
        super.setUp();

        FixedPointMathLib.setDenominator(ONE);

        minLockingDuration = 1 weeks;
        maxLockingDuration = 4 weeks;

        vm.startPrank(deployer);
        rewardsManager = new RCLRewardsManager(
            rclAddress,
            ONE,
            minLockingDuration,
            maxLockingDuration,
            0,
            'Test Staked Position',
            'TST'
        );

        continuousRewardsToken = ERC20(getWMaticAddress());
        continuousRewardsTokenOne = 10 ** continuousRewardsToken.decimals();
        continuousRewardsDistributedAmountPerYear = (365 * continuousRewardsTokenOne) / 10;
        continuousRewards = new ContinuousERC20Rewards(
            address(rewardsManager),
            address(continuousRewardsToken),
            continuousRewardsDistributedAmountPerYear
        );
        vm.stopPrank();

        vm.startPrank(governance);
        rewardsManager.addModule({module: address(continuousRewards), asContinuous: true});
        bytes32 OPERATOR_ROLE = CentralRolesManager(rolesManager).OPERATOR_ROLE();
        CentralRolesManager(rolesManager).linkContractToPool(address(rewardsManager), 'BorrowerA+RCL');
        CentralRolesManager(rolesManager).grantRole(OPERATOR_ROLE, address(rewardsManager));
        vm.stopPrank();

        actionData = ActionData({
            lenderOne: LenderActionData({rate: (10 * ONE) / 100, depositAmount: 1e6 * ONE, initialBalance: 3e6 * ONE}),
            lenderTwo: LenderActionData({
                rate: (11 * ONE) / 100,
                depositAmount: 10e6 * ONE,
                initialBalance: 100e6 * ONE
            }),
            lenderThree: LenderActionData({
                rate: (12 * ONE) / 100,
                depositAmount: 100e6 * ONE,
                initialBalance: 500e6 * ONE
            }),
            lenderFour: LenderActionData({
                rate: (13 * ONE) / 100,
                depositAmount: 10e6 * ONE,
                initialBalance: 50e6 * ONE
            }),
            borrowerInitialBalance: 1e9 * ONE,
            borrowedAmount: 40e6 * ONE,
            continuousRewardsInitialReserve: 1e5 * continuousRewardsTokenOne
        });

        uint256 interests = accrualsFor(actionData.lenderOne.depositAmount, 10 weeks, actionData.lenderOne.rate) +
            accrualsFor(actionData.lenderTwo.depositAmount, 10 weeks, actionData.lenderTwo.rate) +
            accrualsFor(
                actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                10 weeks,
                actionData.lenderThree.rate
            );
        verificationData = VerificationData({
            interests: interests,
            lenderOne: LenderVerificationData({
                interests: accrualsFor(actionData.lenderOne.depositAmount, 10 weeks, actionData.lenderOne.rate),
                continuousRewardsTokenBalance: 0
            }),
            lenderTwo: LenderVerificationData({
                interests: accrualsFor(actionData.lenderTwo.depositAmount, 10 weeks, actionData.lenderTwo.rate),
                continuousRewardsTokenBalance: 0
            }),
            lenderThree: LenderVerificationData({
                interests: accrualsFor(
                    actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                    10 weeks,
                    actionData.lenderThree.rate
                ),
                continuousRewardsTokenBalance: 0
            }),
            lenderFour: LenderVerificationData({interests: 0, continuousRewardsTokenBalance: 0}),
            totalDepositAmount: actionData.lenderOne.depositAmount +
                actionData.lenderTwo.depositAmount +
                actionData.lenderThree.depositAmount +
                actionData.lenderFour.depositAmount,
            distributedRewards: ((10 weeks + 4 days) * continuousRewardsDistributedAmountPerYear) / SECONDS_PER_YEAR
        });

        // top up balances
        fundAccount(token, lenderOne, actionData.lenderOne.initialBalance);
        fundAccount(token, lenderTwo, actionData.lenderTwo.initialBalance);
        fundAccount(token, lenderThree, actionData.lenderThree.initialBalance);
        fundAccount(token, lenderFour, actionData.lenderFour.initialBalance);
        fundAccount(token, borrower, actionData.borrowerInitialBalance);
        fundAccount(continuousRewardsToken, address(continuousRewards), actionData.continuousRewardsInitialReserve);

        for (uint256 i = 0; i < 4; i++) {
            continuousRewardsTracker.lenders.push(
                ContinuousRewardsLenderTracker({stakedAmount: 0, expectedRewards: 0})
            );
        }
    }

    function test() external {
        continuousRewardsTracker.lastUpdateTimestamp = block.timestamp;

        depositInTick({
            token: token,
            amount: actionData.lenderOne.depositAmount,
            rate: actionData.lenderOne.rate,
            lender: lenderOne,
            rcl: rclAddress
        });
        stake({
            positionId: 0,
            lender: lenderOne,
            rewardsManager: address(rewardsManager),
            lockingDuration: minLockingDuration,
            rcl: rclAddress
        });
        registerStake(0, actionData.lenderOne.depositAmount);
        assertErc20Balance({
            expectedBalance: actionData.lenderOne.initialBalance - actionData.lenderOne.depositAmount,
            account: lenderOne,
            token: token
        });

        depositInTick({
            token: token,
            amount: actionData.lenderTwo.depositAmount,
            rate: actionData.lenderTwo.rate,
            lender: lenderTwo,
            rcl: rclAddress
        });
        stake({
            positionId: 1,
            lender: lenderTwo,
            rewardsManager: address(rewardsManager),
            lockingDuration: minLockingDuration,
            rcl: rclAddress
        });
        registerStake(1, actionData.lenderTwo.depositAmount);
        assertErc20Balance({
            expectedBalance: actionData.lenderTwo.initialBalance - actionData.lenderTwo.depositAmount,
            account: lenderTwo,
            token: token
        });

        vm.roll(block.number + 10);
        skip(1 days);

        depositInTick({
            token: token,
            amount: actionData.lenderThree.depositAmount,
            rate: actionData.lenderThree.rate,
            lender: lenderThree,
            rcl: rclAddress
        });
        assertErc20Balance({
            expectedBalance: actionData.lenderThree.initialBalance - actionData.lenderThree.depositAmount,
            account: lenderThree,
            token: token
        });

        depositInTick({
            token: token,
            amount: actionData.lenderFour.depositAmount,
            rate: actionData.lenderFour.rate,
            lender: lenderFour,
            rcl: rclAddress
        });
        assertErc20Balance({
            expectedBalance: actionData.lenderFour.initialBalance - actionData.lenderFour.depositAmount,
            account: lenderFour,
            token: token
        });

        vm.roll(block.number + 10);
        skip(1 days);

        borrowFromRcl({amount: actionData.borrowedAmount, borrower: borrower, rcl: rclAddress});
        assertErc20Balance({
            expectedBalance: actionData.borrowerInitialBalance + actionData.borrowedAmount,
            account: borrower,
            token: token
        });

        uint256 borrowedAmountOfLenderThree = actionData.borrowedAmount -
            actionData.lenderOne.depositAmount -
            actionData.lenderTwo.depositAmount;
        detach({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: actionData.lenderThree.initialBalance - borrowedAmountOfLenderThree,
            account: lenderThree,
            token: token
        });
        stake({
            positionId: 2,
            lender: lenderThree,
            rewardsManager: address(rewardsManager),
            lockingDuration: minLockingDuration,
            rcl: rclAddress
        });
        registerStake(2, borrowedAmountOfLenderThree);

        partialWithdraw({
            lender: lenderFour,
            rcl: rclAddress,
            positionId: 3,
            amount: actionData.lenderFour.depositAmount / 4
        });
        assertErc20Balance({
            expectedBalance: actionData.lenderFour.initialBalance -
                actionData.lenderFour.depositAmount +
                actionData.lenderFour.depositAmount /
                4,
            account: lenderFour,
            token: token
        });
        stake({
            positionId: 3,
            lender: lenderFour,
            rewardsManager: address(rewardsManager),
            lockingDuration: minLockingDuration,
            rcl: rclAddress
        });
        registerStake(3, actionData.lenderFour.depositAmount - actionData.lenderFour.depositAmount / 4);

        vm.roll(block.number + 10000);
        skip(10 weeks);

        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: actionData.borrowedAmount + verificationData.interests
        });
        assertErc20Balance({
            expectedBalance: actionData.borrowerInitialBalance - verificationData.interests,
            account: borrower,
            token: token
        });

        vm.roll(block.number + 10);
        skip(1 days);

        unstake({positionId: 0, lender: lenderOne, rewardsManager: address(rewardsManager)});
        registerUnstake(0);
        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: actionData.lenderOne.initialBalance + verificationData.lenderOne.interests,
            account: lenderOne,
            token: token
        });
        assertErc20Balance({
            expectedBalance: continuousRewardsTracker.lenders[0].expectedRewards,
            account: lenderOne,
            token: continuousRewardsToken
        });

        unstake({positionId: 1, lender: lenderTwo, rewardsManager: address(rewardsManager)});
        registerUnstake(1);
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: actionData.lenderTwo.initialBalance + verificationData.lenderTwo.interests,
            account: lenderTwo,
            token: token
        });
        assertErc20Balance({
            expectedBalance: continuousRewardsTracker.lenders[1].expectedRewards,
            account: lenderTwo,
            token: continuousRewardsToken
        });

        vm.roll(block.number + 10);
        skip(1 days);

        unstake({positionId: 2, lender: lenderThree, rewardsManager: address(rewardsManager)});
        registerUnstake(2);
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: actionData.lenderThree.initialBalance + verificationData.lenderThree.interests,
            account: lenderThree,
            token: token
        });
        assertErc20Balance({
            expectedBalance: continuousRewardsTracker.lenders[2].expectedRewards,
            account: lenderThree,
            token: continuousRewardsToken
        });

        unstake({positionId: 3, lender: lenderFour, rewardsManager: address(rewardsManager)});
        registerUnstake(3);
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        assertErc20Balance({
            expectedBalance: actionData.lenderFour.initialBalance + verificationData.lenderFour.interests,
            account: lenderFour,
            token: token
        });
        assertErc20Balance({
            expectedBalance: continuousRewardsTracker.lenders[3].expectedRewards,
            account: lenderFour,
            token: continuousRewardsToken
        });

        vm.roll(block.number + 70);
        skip(1 weeks);

        address recipient = address(98398943759834);
        disableRewardsManager({governance: governance, recipient: recipient, rewardsManager: address(rewardsManager)});
        assertErc20Balance({expectedBalance: 0, account: recipient, token: token});
        assertErc20Balance({
            expectedBalance: actionData.continuousRewardsInitialReserve - verificationData.distributedRewards,
            account: recipient,
            token: continuousRewardsToken
        });

        assertEmptyCustodian(custodian, 10);
    }

    function registerStake(uint256 index, uint256 amountToDeposit) private {
        registerRewards();

        continuousRewardsTracker.totalStakedAmount += amountToDeposit;
        continuousRewardsTracker.lenders[index].stakedAmount = amountToDeposit;
    }

    function registerClaimRewards() private {
        registerRewards();
    }

    function registerUnstake(uint256 index) private {
        registerRewards();

        continuousRewardsTracker.totalStakedAmount -= continuousRewardsTracker.lenders[index].stakedAmount;
        continuousRewardsTracker.lenders[index].stakedAmount = 0;
    }

    function registerRewards() private {
        uint256 rewards = ((block.timestamp - continuousRewardsTracker.lastUpdateTimestamp) *
            continuousRewardsDistributedAmountPerYear) / SECONDS_PER_YEAR;

        if (rewards > 0) {
            for (uint256 i = 0; i < continuousRewardsTracker.lenders.length; i++) {
                continuousRewardsTracker.lenders[i].expectedRewards +=
                    (rewards * continuousRewardsTracker.lenders[i].stakedAmount) /
                    continuousRewardsTracker.totalStakedAmount;
            }
            continuousRewardsTracker.lastUpdateTimestamp = block.timestamp;
        }
    }
}
