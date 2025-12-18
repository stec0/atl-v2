// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './StateSetup.sol';
import '../../test-utils/External_State_Assertions.sol';

/**
 * @dev Function setup for the functional tests for the Bullet Loan product
 *      Helpers for assertion, derivation and default scenarios are added
 */
abstract contract FunctionalSetup is StateSetup, External_State_Assertions {
    using FixedPointMathLib for uint256;

    uint256 LENDERS_COUNT = 20;

    /*//////////////////////////////////////////////////////////////
                        ASSERT HELPERS
    //////////////////////////////////////////////////////////////*/

    function assertBalance(address account, uint256 expectedBalance) internal {
        assertErc20Balance({expectedBalance: expectedBalance, account: account, token: token, errorMargin: 5});
    }

    function assertBalance(address account, uint256 expectedBalance, uint256 errorMargin) internal {
        assertErc20Balance({
            expectedBalance: expectedBalance,
            account: account,
            token: token,
            errorMargin: errorMargin
        });
    }

    function assertAtLeastBalance(address account, uint256 minBalance) internal {
        assertAtLeastErc20Balance({minBalance: minBalance, account: account, token: token});
    }

    function assertBalanceBetween(address account, uint256 minBalance, uint256 maxBalance) internal {
        assertErc20BalanceBetween({minBalance: minBalance, maxBalance: maxBalance, account: account, token: token});
    }

    function assertEmptyCustodian(uint256 errorMargin) internal {
        uint256 depositedBalance = custodian.depositedBalance();
        assertApproxEqAbs(depositedBalance, 0, errorMargin, 'ERC20 Balance is not as expected');
    }

    error InvalidPoolPhase(LoanTypes.PoolPhase actualPhase, LoanTypes.PoolPhase expectedPhase);

    function requirePoolPhase(LoanTypes.PoolPhase expectedPhase) internal view {
        LoanTypes.PoolPhase actualPhase = bullet.poolPhase();
        if (uint256(actualPhase) != uint256(expectedPhase)) revert InvalidPoolPhase(actualPhase, expectedPhase);
    }

    /*//////////////////////////////////////////////////////////////
                                DATA DERIVATION HELPERS
    //////////////////////////////////////////////////////////////*/

    function expectedTotalDepositedAmount() internal view returns (uint256) {
        return expectedTestInstanceMetadata.totalDepositedAmount;
    }

    function expectedEscrowedAmount() internal view returns (uint256) {
        return expectedTestInstanceMetadata.escrowedAmount;
    }

    function expectedBorrowedAmount() internal view returns (uint256) {
        return expectedTestInstanceMetadata.borrowedAmount;
    }

    function expectedBorrowingFee() internal view returns (uint256) {
        return expectedTestInstanceMetadata.borrowingFee;
    }

    function expectedLenderBorrowedAmount(TestLender memory lender) internal view returns (uint256) {
        if (testTicks[lender.rate].depositedAmount == 0) return 0;
        return
            (lender.amountToDeposit - lender.amountToWithdraw_BuildingPhase)
                .mul(testTicks[lender.rate].borrowedAmount, ONE)
                .div(testTicks[lender.rate].depositedAmount, ONE);
    }

    function expectedLenderNonborrowedAmount(TestLender memory lender) internal view returns (uint256) {
        uint256 lenderBorrowedAmount = expectedLenderBorrowedAmount(lender);
        uint256 nonBorrowedLenderAmount = lender.amountToDeposit -
            lender.amountToWithdraw_BuildingPhase -
            lenderBorrowedAmount;
        return nonBorrowedLenderAmount;
    }

    function expectedRepaymentFee(uint256 interests) internal view returns (uint256) {
        return interests.mul(feesController.getInterestFeesRate(address(bullet)), ONE);
    }

    /*//////////////////////////////////////////////////////////////
                        DEFAULT SCENARIOS
    //////////////////////////////////////////////////////////////*/

    function warpOneBlock() public {
        vm.warp(block.timestamp + 5);
        vm.roll(block.number + 1);
    }

    /**
     * @dev Default generation of test parameters
     * It should be replaced at the test level if a different generation is needed
     */
    function defineTestParameters_default()
        internal
        view
        returns (bytes memory, bytes memory, bytes memory, TestLender[] memory, TestBorrower memory)
    {
        uint256 minRate = (5 * ONE) / 100;
        uint256 maxRate = (15 * ONE) / 100;
        uint256 rateSpacing = (2 * ONE) / 100;
        bytes memory ratesAmountsConfig = abi.encode(
            minRate,
            maxRate,
            rateSpacing,
            150 * 1e6 * ONE, // Target origination amount
            5 * ONE, // Late repayment fee rate
            (10 * ONE) / 100, // Cancellation fee percentage
            ONE, // Min deposit amount
            0 // Min target origination amount
        );

        bytes memory durationsConfig = abi.encode(
            36.5 days, // Loan duration
            1 days, // Repayment period duration
            1 days, // Origination period duration
            1 days, // Book building period duration
            0 // Payment period
        );

        bytes memory feesControllerConfig = abi.encode(
            0, // Withdrawal fee
            0, // exitFeesInflectionThreshold
            0, // exitFeesMinRate
            0, // exitFeesInflectionRate
            0, // exitFeesMaxRate
            ONE / 10, // Borrowing fee percentage
            (2 * ONE) / 10 // Repayment fee percentage
        );

        TestLender[] memory testLenders = new TestLender[](LENDERS_COUNT);
        uint256 ratesCount = (maxRate - minRate) / rateSpacing + 1;
        for (uint160 i = 0; i < LENDERS_COUNT; i++) {
            uint256 rate = minRate + (i % ratesCount) * rateSpacing;
            address account = address(uint160(uint256(block.number + i)));
            // With this repartition, total amount to deposit will be LENDERS_COUNT * (LENDERS_COUNT + 1) / 2
            // Equal to 210__000_000 with LENDERS_COUNT = 20
            uint256 amountToDeposit = (i + 1) * 1e6 * ONE;
            // With this repartition, total amount to withdraw will be 1 + (LENDERS_COUNT - 1) / 2 * ((LENDERS_COUNT - 1) / 2 + 2) * 0.1
            // Equal to 10000 with LENDERS_COUNT = 20
            uint256 amountToWithdraw = i % 2 == 0 ? amountToDeposit / 10 : 0;
            bool shouldWithdrawNonborrowedFunds = i % 3 != 0;
            TestLender memory testLender = TestLender({
                index: i,
                account: account,
                rate: rate,
                amountToDeposit: amountToDeposit,
                amountToWithdraw_BuildingPhase: amountToWithdraw,
                shouldWithdrawNonborrowedFunds: shouldWithdrawNonborrowedFunds,
                initialBalance: amountToDeposit
            });
            testLenders[i] = testLender;
        }

        TestBorrower memory testBorrower = TestBorrower({
            account: address(uint160(uint256(keccak256('BORROWER')))),
            initialBalance: 2000 * 1e6 * ONE
        });
        return (ratesAmountsConfig, durationsConfig, feesControllerConfig, testLenders, testBorrower);
    }

    /**
     * @dev Default scenario for the inactive phase
     * 1. the borrower role is granted to the borrower by the governance
     * 2. the escrowed amount is approved in order to be sent to the contract
     * 3. the book building phase is enabled by transferring the escrowed amount
     */
    function runInactivePhase_default() internal {
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, 'SBIFunctionalTest'));
        rolesManager.grantRole(role, borrower.account);
        vm.prank(bulletAddress, bulletAddress);
        assertTrue(rolesManager.isBorrower(borrower.account));
        vm.startPrank(borrower.account);
        token.approve(address(custodian), expectedTestInstanceMetadata.escrowedAmount);
        bullet.enableBookBuildingPhase();
        vm.stopPrank();

        assertBalance(borrower.account, borrower.initialBalance - expectedTestInstanceMetadata.escrowedAmount);
    }

    /**
     * @dev Default scenario for the book building phase
     * 1. each lender approves its deposit and deposit to its rate
     * 2. each lender withdraws the configured amount, if any
     * 3. time travel to the end of the book building period
     * 4. the origination phase is enabled by the governance
     */
    function runBookBuildingPhase_default() internal {
        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            vm.startPrank(lender.account);
            token.approve(address(custodian), lender.amountToDeposit);
            bullet.deposit(lender.rate, lender.amountToDeposit, lender.account);
            vm.stopPrank();
            assertBalance(lender.account, 0);

            if (i % 2 == 0) {
                warpOneBlock();
            }
        }

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (lender.amountToWithdraw_BuildingPhase > 0) {
                vm.prank(lender.account);
                bullet.withdraw(lender.index, lender.amountToWithdraw_BuildingPhase);
                assertBalance(lender.account, lender.amountToWithdraw_BuildingPhase);

                if (i % 2 == 0) {
                    warpOneBlock();
                }
            }
        }

        uint256 totalDepositedAmount = expectedTotalDepositedAmount();
        uint256 escrowedAmount = expectedEscrowedAmount();
        assertBalance(address(custodian), escrowedAmount + totalDepositedAmount);

        vm.prank(governance, governance);
        vm.expectRevert(LoanErrors.LOAN_BOOK_BUILDING_TIME_NOT_OVER.selector);
        bullet.enableOriginationPhase();

        vm.roll(block.number + 10);
        vm.warp(block.timestamp + bullet.BOOK_BUILDING_PERIOD_DURATION() + 1);

        vm.prank(governance, governance);
        bullet.enableOriginationPhase();
    }

    /**
     * @dev method in order to allow each lender to withdraw the non borrowed funds
     */
    function partiallyWithdrawUnmatchedFunds_default() internal {
        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (lender.shouldWithdrawNonborrowedFunds) {
                uint256 nonBorrowedAmount = expectedLenderNonborrowedAmount(lender);
                if (nonBorrowedAmount > 0) {
                    vm.prank(lender.account, lender.account);
                    bullet.withdraw(lender.index);
                    assertBalance(lender.account, lender.amountToWithdraw_BuildingPhase + nonBorrowedAmount);

                    if (i % 2 == 0) {
                        warpOneBlock();
                    }
                }
            }
        }
    }
}
