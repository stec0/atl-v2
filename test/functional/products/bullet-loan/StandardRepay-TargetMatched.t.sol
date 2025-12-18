// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './Setup.sol';

contract BulletStandardRepayWithTargetOriginationMatchedTest is FunctionalSetup {
    using FixedPointMathLib for uint256;

    function setUp() public virtual override {
        super.setUp();
    }

    function test() public virtual {
        requirePoolPhase(LoanTypes.PoolPhase.INACTIVE);

        // ####### Inactive phase #######
        // Borrower is able to go to the Book Building Phase by depositing the escrow

        runInactivePhase_default();

        warpOneBlock();

        requirePoolPhase(LoanTypes.PoolPhase.BOOK_BUILDING);

        // ####### Book Building phase #######
        // Deposits and withdraws are made
        // Governance is able to enable the origination phase once the parametrized book building period duration has passed

        runBookBuildingPhase_default();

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

        vm.prank(governance, governance);
        bullet.withdrawFees();

        assertBalance(borrower.account, borrower.initialBalance + borrowedAmount - borrowingFee);
        assertBalance(address(feesController), borrowingFee);
        requirePoolPhase(LoanTypes.PoolPhase.ISSUED);

        // ####### Issued phase #######
        // Part of unmatched funds are withdrawn
        // Borrower is able to repay once the parametrized loan duration has passed

        partiallyWithdrawUnmatchedFunds_default();

        uint256 repayTimestamp = borrowTimestamp + bullet.LOAN_DURATION();
        vm.roll(block.number + 20);
        vm.warp(repayTimestamp);

        uint256 interests = expectedInterests();
        uint256 repaidAmount = borrowedAmount + interests;

        vm.startPrank(borrower.account);
        token.approve(address(bullet), repaidAmount);
        bullet.repay();
        vm.stopPrank();

        vm.prank(governance, governance);
        bullet.withdrawFees();

        assertBalance(borrower.account, borrower.initialBalance - borrowingFee - interests);
        assertBalance({
            account: address(feesController),
            expectedBalance: borrowingFee + expectedRepaymentFee(interests),
            errorMargin: 10
        });

        vm.roll(block.number + 30);
        vm.warp(block.timestamp + 1000);

        requirePoolPhase(LoanTypes.PoolPhase.REPAID);

        // ####### Repaid phase #######
        // Lenders are able to withdraw with interest

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (shouldLenderWithdraw(lender)) {
                vm.prank(lender.account, lender.account);
                bullet.withdraw(i);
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

        // ####### Fees withdrawal #######
        // Governance withdraw the accumulated fees
        uint256 governanceStartingBalance = token.balanceOf(governance);
        vm.prank(governance, governance);
        feesController.withdrawGovernanceFees(governance);

        uint256 withdrawnFees = token.balanceOf(governance) - governanceStartingBalance;

        assertApproxEqAbs(withdrawnFees, borrowingFee + expectedRepaymentFee(interests), 20, 'fees error');

        assertEmptyCustodian({errorMargin: 10});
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
}
