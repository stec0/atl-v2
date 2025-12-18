// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../src/common/rewards/modules/TermERC20Rewards.sol';
import '../../../../src/common/rewards/modules/RateWeightedTermERC20Rewards.sol';
import '../../../../src/products/RevolvingCreditLines/RCLRewardsManager.sol';
import './RevolvingCreditLineDeployment.sol';

contract StakingTermERC20AndRateWeightedTermERC20 is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 minLockingDuration;
    uint256 maxLockingDuration;
    RCLRewardsManager rewardsManager;

    uint256 baseMultiplier;
    uint256 maxMultiplier;

    TermERC20Rewards termRewards;
    ERC20 termRewardsToken;
    uint256 termRewardsTokenOne;
    uint256 termRewardsDistributionRate;

    RateWeightedTermERC20Rewards rateTermRewards;
    ERC20 rateTermRewardsToken;
    uint256 rateTermRewardsTokenOne;
    uint256 rateTermRewardsDistributionRate;

    struct LenderActionData {
        uint256 rate;
        uint256 depositAmount;
        uint256 initialBalance;
        uint256 lockingDuration;
    }
    struct ActionData {
        LenderActionData lenderOne;
        LenderActionData lenderTwo;
        LenderActionData lenderThree;
        LenderActionData lenderFour;
        uint256 borrowerInitialBalance;
        uint256 borrowedAmount;
        uint256 termRewardsInitialReserve;
        uint256 rateTermRewardsInitialReserve;
    }

    struct LenderVerificationData {
        uint256 interests;
        uint256 termRewardsAmount;
        uint256 rateTermRewardsAmount;
    }
    struct VerificationData {
        uint256 interests;
        LenderVerificationData lenderOne;
        LenderVerificationData lenderTwo;
        LenderVerificationData lenderThree;
        LenderVerificationData lenderFour;
    }

    ActionData actionData;
    VerificationData verificationData;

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

        baseMultiplier = RAY;
        maxMultiplier = RAY + RAY / 2;

        termRewardsToken = ERC20(getWMaticAddress());
        termRewardsTokenOne = 10 ** termRewardsToken.decimals();
        termRewardsDistributionRate = termRewardsTokenOne / 1e4;
        termRewards = new TermERC20Rewards(
            address(rewardsManager),
            address(termRewardsToken),
            termRewardsDistributionRate,
            baseMultiplier,
            maxMultiplier
        );

        maxRate = (13 * ONE) / 100;

        rateTermRewardsToken = ERC20(getWETHAddress());
        rateTermRewardsTokenOne = 10 ** rateTermRewardsToken.decimals();
        rateTermRewardsDistributionRate = rateTermRewardsTokenOne / 5e3;
        rateTermRewards = new RateWeightedTermERC20Rewards(
            address(rewardsManager),
            address(rateTermRewardsToken),
            rateTermRewardsDistributionRate,
            baseMultiplier,
            maxMultiplier,
            maxRate
        );
        vm.stopPrank();

        vm.startPrank(governance);
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});
        rewardsManager.addModule({module: address(rateTermRewards), asContinuous: false});
        bytes32 OPERATOR_ROLE = CentralRolesManager(rolesManager).OPERATOR_ROLE();
        CentralRolesManager(rolesManager).linkContractToPool(address(rewardsManager), 'BorrowerA+RCL');
        CentralRolesManager(rolesManager).grantRole(OPERATOR_ROLE, address(rewardsManager));
        vm.stopPrank();

        actionData = ActionData({
            lenderOne: LenderActionData({
                rate: (10 * ONE) / 100,
                depositAmount: 1e6 * ONE,
                initialBalance: 3e6 * ONE,
                lockingDuration: minLockingDuration
            }),
            lenderTwo: LenderActionData({
                rate: (11 * ONE) / 100,
                depositAmount: 10e6 * ONE,
                initialBalance: 50e6 * ONE,
                lockingDuration: minLockingDuration + 1 weeks
            }),
            lenderThree: LenderActionData({
                rate: (12 * ONE) / 100,
                depositAmount: 100e6 * ONE,
                initialBalance: 500e6 * ONE,
                lockingDuration: minLockingDuration + 2 weeks
            }),
            lenderFour: LenderActionData({
                rate: (13 * ONE) / 100,
                depositAmount: 10e6 * ONE,
                initialBalance: 50e6 * ONE,
                lockingDuration: maxLockingDuration
            }),
            borrowerInitialBalance: 1e9 * ONE,
            borrowedAmount: 40e6 * ONE,
            termRewardsInitialReserve: 1e5 * termRewardsTokenOne,
            rateTermRewardsInitialReserve: 1e5 * rateTermRewardsTokenOne
        });

        uint256 interests = accrualsFor(actionData.lenderOne.depositAmount, 10 weeks, actionData.lenderOne.rate) +
            accrualsFor(actionData.lenderTwo.depositAmount, 10 weeks, actionData.lenderTwo.rate) +
            accrualsFor(
                actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                10 weeks,
                actionData.lenderThree.rate
            );
        // Expected amounts of lender three are explained because the user will detach and then stake
        // Expected amounts of lender four are explained because the user will partially withdraw and then stake
        verificationData = VerificationData({
            interests: interests,
            lenderOne: LenderVerificationData({
                interests: accrualsFor(actionData.lenderOne.depositAmount, 10 weeks, actionData.lenderOne.rate),
                termRewardsAmount: computeExpectedTermRewardsAmount(
                    actionData.lenderOne.depositAmount,
                    actionData.lenderOne.lockingDuration
                ),
                rateTermRewardsAmount: computeExpectedRateTermRewardsAmount(
                    actionData.lenderOne.depositAmount,
                    actionData.lenderOne.lockingDuration,
                    actionData.lenderOne.rate
                )
            }),
            lenderTwo: LenderVerificationData({
                interests: accrualsFor(actionData.lenderTwo.depositAmount, 10 weeks, actionData.lenderTwo.rate),
                termRewardsAmount: computeExpectedTermRewardsAmount(
                    actionData.lenderTwo.depositAmount,
                    actionData.lenderTwo.lockingDuration
                ),
                rateTermRewardsAmount: computeExpectedRateTermRewardsAmount(
                    actionData.lenderTwo.depositAmount,
                    actionData.lenderTwo.lockingDuration,
                    actionData.lenderTwo.rate
                )
            }),
            lenderThree: LenderVerificationData({
                interests: accrualsFor(
                    actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                    10 weeks,
                    actionData.lenderThree.rate
                ),
                termRewardsAmount: computeExpectedTermRewardsAmount(
                    actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                    actionData.lenderThree.lockingDuration
                ),
                rateTermRewardsAmount: computeExpectedRateTermRewardsAmount(
                    actionData.borrowedAmount - actionData.lenderOne.depositAmount - actionData.lenderTwo.depositAmount,
                    actionData.lenderThree.lockingDuration,
                    actionData.lenderThree.rate
                )
            }),
            lenderFour: LenderVerificationData({
                interests: 0,
                termRewardsAmount: computeExpectedTermRewardsAmount(
                    actionData.lenderFour.depositAmount - actionData.lenderFour.depositAmount / 4,
                    actionData.lenderFour.lockingDuration
                ),
                rateTermRewardsAmount: computeExpectedRateTermRewardsAmount(
                    actionData.lenderFour.depositAmount - actionData.lenderFour.depositAmount / 4,
                    actionData.lenderFour.lockingDuration,
                    actionData.lenderFour.rate
                )
            })
        });

        // top up balances
        fundAccount(token, lenderOne, actionData.lenderOne.initialBalance);
        fundAccount(token, lenderTwo, actionData.lenderTwo.initialBalance);
        fundAccount(token, lenderThree, actionData.lenderThree.initialBalance);
        fundAccount(token, lenderFour, actionData.lenderFour.initialBalance);
        fundAccount(token, borrower, actionData.borrowerInitialBalance);
        fundAccount(termRewardsToken, address(termRewards), actionData.termRewardsInitialReserve);
        fundAccount(rateTermRewardsToken, address(rateTermRewards), actionData.rateTermRewardsInitialReserve);
    }

    function test() external {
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
            lockingDuration: actionData.lenderOne.lockingDuration,
            rcl: rclAddress
        });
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
            lockingDuration: actionData.lenderTwo.lockingDuration,
            rcl: rclAddress
        });
        assertErc20Balance({
            expectedBalance: actionData.lenderTwo.initialBalance - actionData.lenderTwo.depositAmount,
            account: lenderTwo,
            token: token
        });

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

        vm.roll(block.number + 100);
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
            lockingDuration: actionData.lenderThree.lockingDuration,
            rcl: rclAddress
        });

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
            lockingDuration: actionData.lenderFour.lockingDuration,
            rcl: rclAddress
        });

        // No rewards have been unlocked yet
        vm.roll(block.number + 1000);
        skip(1 weeks - 2 days);

        unstake({positionId: 1, lender: lenderTwo, rewardsManager: address(rewardsManager)});
        assertErc20Balance({expectedBalance: 0, account: lenderTwo, token: termRewardsToken});
        assertErc20Balance({expectedBalance: 0, account: lenderTwo, token: rateTermRewardsToken});

        vm.roll(block.number + 10000);
        skip(9 weeks);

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

        unstake({positionId: 0, lender: lenderOne, rewardsManager: address(rewardsManager)});
        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 0});
        assertErc20Balance({
            expectedBalance: actionData.lenderOne.initialBalance + verificationData.lenderOne.interests,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderOne.termRewardsAmount,
            account: lenderOne,
            token: termRewardsToken
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderOne.rateTermRewardsAmount,
            account: lenderOne,
            token: rateTermRewardsToken
        });

        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        assertErc20Balance({
            expectedBalance: actionData.lenderTwo.initialBalance + verificationData.lenderTwo.interests,
            account: lenderTwo,
            token: token,
            errorMargin: 10
        });

        unstake({positionId: 2, lender: lenderThree, rewardsManager: address(rewardsManager)});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        assertErc20Balance({
            expectedBalance: actionData.lenderThree.initialBalance + verificationData.lenderThree.interests,
            account: lenderThree,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderThree.termRewardsAmount,
            account: lenderThree,
            token: termRewardsToken
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderThree.rateTermRewardsAmount,
            account: lenderThree,
            token: rateTermRewardsToken
        });

        unstake({positionId: 3, lender: lenderFour, rewardsManager: address(rewardsManager)});
        withdraw({lender: lenderFour, rcl: rclAddress, positionId: 3});
        assertErc20Balance({
            expectedBalance: actionData.lenderFour.initialBalance + verificationData.lenderFour.interests,
            account: lenderFour,
            token: token,
            errorMargin: 10
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderFour.termRewardsAmount,
            account: lenderFour,
            token: termRewardsToken
        });
        assertErc20Balance({
            expectedBalance: verificationData.lenderFour.rateTermRewardsAmount,
            account: lenderFour,
            token: rateTermRewardsToken
        });

        address recipient = address(98398943759834);
        disableRewardsManager({governance: governance, recipient: recipient, rewardsManager: address(rewardsManager)});
        assertErc20Balance({expectedBalance: 0, account: recipient, token: token});
        assertErc20Balance({
            expectedBalance: actionData.termRewardsInitialReserve -
                verificationData.lenderOne.termRewardsAmount -
                verificationData.lenderThree.termRewardsAmount -
                verificationData.lenderFour.termRewardsAmount,
            account: recipient,
            token: termRewardsToken
        });
        assertErc20Balance({
            expectedBalance: actionData.rateTermRewardsInitialReserve -
                verificationData.lenderOne.rateTermRewardsAmount -
                verificationData.lenderThree.rateTermRewardsAmount -
                verificationData.lenderFour.rateTermRewardsAmount,
            account: recipient,
            token: rateTermRewardsToken
        });

        assertEmptyCustodian(custodian, 10);
    }

    function computeExpectedTermRewardsAmount(
        uint256 depositAmount,
        uint256 lockingDuration
    ) internal view returns (uint256) {
        if (lockingDuration == minLockingDuration)
            return ((depositAmount / ONE) * termRewardsDistributionRate * lockingDuration) / SECONDS_PER_YEAR;

        uint256 multiplier = baseMultiplier +
            ((baseMultiplier / 2) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);

        return
            ((((depositAmount / ONE) * termRewardsDistributionRate * lockingDuration)) * multiplier) /
            baseMultiplier /
            SECONDS_PER_YEAR;
    }

    function computeExpectedRateTermRewardsAmount(
        uint256 depositAmount,
        uint256 lockingDuration,
        uint256 rate
    ) internal view returns (uint256) {
        if (lockingDuration == minLockingDuration || rate >= maxRate)
            return ((depositAmount / ONE) * rateTermRewardsDistributionRate * lockingDuration) / SECONDS_PER_YEAR;

        uint256 multiplier = baseMultiplier +
            ((((baseMultiplier / 2) * (maxRate - rate)) / maxRate) * (lockingDuration - minLockingDuration)) /
            (maxLockingDuration - minLockingDuration);

        return
            ((((depositAmount / ONE) * rateTermRewardsDistributionRate * lockingDuration)) * multiplier) /
            baseMultiplier /
            SECONDS_PER_YEAR;
    }
}
