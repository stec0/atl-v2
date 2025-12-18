// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../src/common/rewards/modules/ContinuousERC20Rewards.sol';
import '../../../../src/common/rewards/modules/RateWeightedTermERC20Rewards.sol';
import '../../../../src/products/Loans/LoanBase/LoanRewardsManager.sol';

import './Setup.sol';

contract SBIStakingRateWeightedTermERC20AndContinousERC20 is FunctionalSetup {
    using FixedPointMathLib for uint256;
    LoanRewardsManager rewardsManager;
    uint256 minPositionValue;

    RateWeightedTermERC20Rewards termRewards;
    ERC20 termRewardsToken;
    uint256 termRewardsTokenOne;
    uint256 termRewardsDistributionRate;
    uint256 baseMultiplier;
    uint256 maxMultiplier;
    uint256 maxRate;

    ContinuousERC20Rewards continuousRewards;
    ERC20 continuousRewardsToken;
    uint256 continuousRewardsTokenOne;
    uint256 continuousRewardsDistributedAmountPerYear;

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

    function setUp() public virtual override {
        super.setUp();

        minPositionValue = 5 * ONE;

        vm.startPrank(deployer);
        rewardsManager = new LoanRewardsManager(address(bullet), minPositionValue, 'Test Staked Position', 'TST');

        termRewardsToken = ERC20(getWETHAddress());
        termRewardsTokenOne = 10 ** termRewardsToken.decimals();
        termRewardsDistributionRate = termRewardsTokenOne / 1e4;
        baseMultiplier = RAY;
        maxMultiplier = RAY + RAY / 2;
        maxRate = bullet.MAX_RATE() - 3 * bullet.RATE_SPACING();
        termRewards = new RateWeightedTermERC20Rewards(
            address(rewardsManager),
            address(termRewardsToken),
            termRewardsDistributionRate,
            baseMultiplier,
            maxMultiplier,
            maxRate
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
        rewardsManager.addModule({module: address(termRewards), asContinuous: false});
        bytes32 OPERATOR_ROLE = rolesManager.OPERATOR_ROLE();
        rolesManager.linkContractToPool(address(rewardsManager), instanceId);
        rolesManager.grantRole(OPERATOR_ROLE, address(rewardsManager));
        vm.stopPrank();

        fundAccount(termRewardsToken, address(termRewards), 1e5 * termRewardsTokenOne);
        fundAccount(continuousRewardsToken, address(continuousRewards), 1e5 * continuousRewardsTokenOne);

        for (uint256 i = 0; i < lenders.length; i++) {
            continuousRewardsTracker.lenders.push(
                ContinuousRewardsLenderTracker({stakedAmount: 0, expectedRewards: 0})
            );
        }
    }

    function test() public virtual {
        requirePoolPhase(LoanTypes.PoolPhase.INACTIVE);

        // ####### Inactive phase #######
        // Borrower is able to go to the Book Building Phase by depositing the escrow

        runInactivePhase_default();

        requirePoolPhase(LoanTypes.PoolPhase.BOOK_BUILDING);

        // ####### Book Building phase #######
        // Deposits, stakes and withdraws are made
        // Governance is able to enable the origination phase once the parametrized book building period duration has passed

        uint256 bookBuildingDuration = bullet.BOOK_BUILDING_PERIOD_DURATION();

        continuousRewardsTracker.lastUpdateTimestamp = block.timestamp;
        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            vm.startPrank(lender.account);

            token.approve(address(custodian), lender.amountToDeposit);
            bullet.deposit(lender.rate, lender.amountToDeposit, lender.account);

            bullet.approve(address(rewardsManager), lender.index);
            rewardsManager.stake(lender.index);
            registerStake(lender.index);

            vm.stopPrank();

            assertBalance(lender.account, 0);
            if (i % 2 == 0) {
                uint256 nextStakeTimestamp = block.timestamp + (2 * bookBuildingDuration) / lenders.length;

                vm.warp(nextStakeTimestamp);
                vm.roll(block.number + 10);
            }
        }

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (lender.amountToWithdraw_BuildingPhase > 0) {
                vm.startPrank(lender.account);

                rewardsManager.unstake(lender.index);
                registerUnstake(lender.index);

                bullet.withdraw(lender.index, lender.amountToWithdraw_BuildingPhase);

                vm.stopPrank();

                assertBalance(lender.account, lender.amountToWithdraw_BuildingPhase);
                assertErc20Balance({expectedBalance: 0, account: lender.account, token: termRewardsToken});
                assertErc20Balance({
                    expectedBalance: continuousRewardsTracker.lenders[lender.index].expectedRewards,
                    account: lender.account,
                    token: continuousRewardsToken,
                    errorMargin: 10
                });

                if (i % 2 == 0) {
                    warpOneBlock();
                }
            }
        }

        vm.prank(governance, governance);
        bullet.enableOriginationPhase();

        requirePoolPhase(LoanTypes.PoolPhase.ORIGINATION);

        uint256 borrowTimestamp = block.timestamp + 50;
        vm.roll(block.number + 10);
        vm.warp(borrowTimestamp);

        // ####### Origination phase #######
        // Borrower is able to borrow

        uint256 borrowedAmount = expectedBorrowedAmount();
        uint256 borrowingFee = expectedBorrowingFee();

        vm.prank(borrower.account, borrower.account);
        bullet.borrow(expectedBorrowedAmount(), borrower.account);

        assertBalance(borrower.account, borrower.initialBalance + borrowedAmount - borrowingFee);
        requirePoolPhase(LoanTypes.PoolPhase.ISSUED);

        // ####### Issued phase #######
        // Part of unmatched funds are withdrawn
        // Borrower is able to repay once the parametrized loan duration has passed

        partiallyWithdrawUnmatchedFunds();

        uint256 repayTimestamp = borrowTimestamp + bullet.LOAN_DURATION();
        vm.roll(block.number + 20);
        vm.warp(repayTimestamp);

        uint256 interests = expectedInterests();
        uint256 repaidAmount = borrowedAmount + interests;

        vm.startPrank(borrower.account);
        token.approve(address(bullet), repaidAmount);
        bullet.repay();
        vm.stopPrank();

        assertBalance(borrower.account, borrower.initialBalance - borrowingFee - interests);

        vm.roll(block.number + 30);
        vm.warp(block.timestamp + 1000);

        requirePoolPhase(LoanTypes.PoolPhase.REPAID);

        // ####### Repaid phase #######
        // Part of the lenders claim their rewards
        // Lenders are able to unstake and withdraw with interest

        for (uint256 i = 0; i < lenders.length; i++) {
            if (i % 3 == 0) {
                TestLender memory lender = lenders[i];

                uint256 termRewardsAmount;
                if (rewardsManager.isStaked(lender.index)) {
                    termRewardsAmount = expectedTermRewards(lender);

                    vm.prank(lender.account);
                    rewardsManager.claimRewards(lender.index);
                    registerClaimRewards();
                }
                assertErc20Balance({
                    expectedBalance: termRewardsAmount,
                    account: lender.account,
                    token: termRewardsToken
                });
                assertErc20Balance({
                    expectedBalance: continuousRewardsTracker.lenders[lender.index].expectedRewards,
                    account: lender.account,
                    token: continuousRewardsToken,
                    errorMargin: 10
                });

                if (i % 2 == 0) {
                    warpOneBlock();
                }
            }
        }

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (shouldLenderWithdraw(lender)) {
                vm.startPrank(lender.account);

                uint256 termRewardsAmount;
                if (rewardsManager.isStaked(lender.index)) {
                    termRewardsAmount = expectedTermRewards(lender);
                    rewardsManager.unstake(lender.index);
                    registerUnstake(lender.index);
                }
                assertErc20Balance({
                    expectedBalance: termRewardsAmount,
                    account: lender.account,
                    token: termRewardsToken
                });
                assertErc20Balance({
                    expectedBalance: continuousRewardsTracker.lenders[lender.index].expectedRewards,
                    account: lender.account,
                    token: continuousRewardsToken,
                    errorMargin: 20
                });

                bullet.withdraw(lender.index);

                vm.stopPrank();

                if (i % 2 == 0) {
                    warpOneBlock();
                }
            }
        }

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            uint256 lenderInterests = expectedLenderInterests(lender);
            assertBalance(lender.account, lender.initialBalance + lenderInterests);
        }

        address recipient = address(9328928732948329048230489);
        vm.prank(governance);
        rewardsManager.disable(recipient);

        assertAtLeastErc20Balance({token: termRewardsToken, account: recipient, minBalance: termRewardsTokenOne});
        assertAtLeastErc20Balance({
            token: continuousRewardsToken,
            account: recipient,
            minBalance: continuousRewardsTokenOne
        });

        assertEmptyCustodian({errorMargin: 10});
    }

    /*//////////////////////////////////////////////////////////////
                               HELPERS
    //////////////////////////////////////////////////////////////*/

    function partiallyWithdrawUnmatchedFunds() internal {
        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (lender.shouldWithdrawNonborrowedFunds) {
                uint256 nonBorrowedAmount = expectedLenderNonborrowedAmount(lender);

                if (nonBorrowedAmount > 0) {
                    vm.startPrank(lender.account, lender.account);

                    uint256 startBalance = token.balanceOf(lender.account);

                    bool hasAlreadyUnstake = lender.amountToWithdraw_BuildingPhase > 0;
                    if (!hasAlreadyUnstake) {
                        rewardsManager.unstake(lender.index);
                        registerUnstake(lender.index);
                    }
                    bullet.withdraw(lender.index);

                    vm.stopPrank();

                    assertBalance(lender.account, startBalance + nonBorrowedAmount);
                    assertErc20Balance({expectedBalance: 0, account: lender.account, token: termRewardsToken});
                    assertErc20Balance({
                        expectedBalance: continuousRewardsTracker.lenders[lender.index].expectedRewards,
                        account: lender.account,
                        token: continuousRewardsToken,
                        errorMargin: 10
                    });

                    if (i % 2 == 0) {
                        warpOneBlock();
                    }
                }
            }
        }
    }

    /*//////////////////////////////////////////////////////////////
                                TEST SETUP
    //////////////////////////////////////////////////////////////*/

    function defineTestParameters()
        internal
        view
        virtual
        override
        returns (bytes memory, bytes memory, bytes memory, TestLender[] memory, TestBorrower memory)
    {
        return defineTestParameters_default();
    }

    /*//////////////////////////////////////////////////////////////
                                DATA DERIVATION HELPERS
    //////////////////////////////////////////////////////////////*/

    function expectedTickInterests(uint256 rate) internal view returns (uint256) {
        return
            testTicks[rate].borrowedAmount.div(TimeValue.getDiscountFactor(rate, bullet.LOAN_DURATION(), ONE), ONE) -
            testTicks[rate].borrowedAmount;
    }

    function expectedInterests() internal view returns (uint256) {
        uint256 interests = 0;
        for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
            uint256 tickInterests = expectedTickInterests(rate);
            interests += tickInterests;
        }
        return interests;
    }

    function expectedTermRewards(TestLender memory lender) internal view returns (uint256) {
        uint256 lendersCount = lenders.length;
        uint256 lockingDuration = (bullet.BOOK_BUILDING_PERIOD_DURATION() *
            (lendersCount - ((lender.index + 1) / 2) * 2)) /
            lendersCount +
            bullet.LOAN_DURATION();

        uint256 multiplier;
        if (lender.rate < maxRate) {
            // Formula is "simplified" thanks to
            // - choice of maxMultiplier = 3/2 * baseMultiplier
            // - staking is made at regular interval in the book building phase
            // - deposit distribution of lenders
            multiplier =
                baseMultiplier +
                (baseMultiplier * (((lendersCount - ((lender.index + 1) / 2) * 2)) * (maxRate - lender.rate))) /
                maxRate /
                2 /
                lendersCount;
        } else {
            multiplier = baseMultiplier;
        }

        uint256 rewards = (((lender.initialBalance / ONE) *
            ((termRewardsDistributionRate * termRewardsTokenOne) / WAD) *
            lockingDuration) * multiplier) /
            365 days /
            baseMultiplier;
        return rewards;
    }

    function shouldLenderWithdraw(TestLender memory lender) internal view returns (bool) {
        uint256 lenderBorrowedAmount = expectedLenderBorrowedAmount(lender);

        if (lenderBorrowedAmount == 0) {
            if (lender.shouldWithdrawNonborrowedFunds) return false;
        }
        return true;
    }

    function expectedLenderInterests(TestLender memory lender) internal view returns (uint256) {
        uint256 lenderBorrowedAmount = expectedLenderBorrowedAmount(lender);

        if (lenderBorrowedAmount == 0) {
            return 0;
        }

        uint256 tickInterests = expectedTickInterests(lender.rate);
        uint256 tickFees = expectedRepaymentFee(tickInterests);

        uint256 lenderBorrowedAmountWithInterest = lenderBorrowedAmount
            .mul(testTicks[lender.rate].borrowedAmount + tickInterests - tickFees, ONE)
            .div(testTicks[lender.rate].borrowedAmount, ONE);

        return lenderBorrowedAmountWithInterest - lenderBorrowedAmount;
    }

    function registerStake(uint256 index) private {
        registerRewards();

        continuousRewardsTracker.totalStakedAmount += lenders[index].amountToDeposit;
        continuousRewardsTracker.lenders[index].stakedAmount = lenders[index].amountToDeposit;
    }

    function registerClaimRewards() private {
        registerRewards();
    }

    function registerUnstake(uint256 index) private {
        registerRewards();

        continuousRewardsTracker.totalStakedAmount -= lenders[index].amountToDeposit;
        continuousRewardsTracker.lenders[index].stakedAmount = 0;
    }

    function registerRewards() private {
        uint256 rewards = ((block.timestamp - continuousRewardsTracker.lastUpdateTimestamp) *
            continuousRewardsDistributedAmountPerYear) / SECONDS_PER_YEAR;

        if (rewards > 0) {
            for (uint256 i = 0; i < lenders.length; i++) {
                continuousRewardsTracker.lenders[i].expectedRewards +=
                    (rewards * continuousRewardsTracker.lenders[i].stakedAmount) /
                    continuousRewardsTracker.totalStakedAmount;
            }
            continuousRewardsTracker.lastUpdateTimestamp = block.timestamp;
        }
    }
}
