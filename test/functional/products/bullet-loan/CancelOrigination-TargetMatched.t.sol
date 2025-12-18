// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './Setup.sol';

contract BulletCancelOriginationWithTargetMatchedTest is FunctionalSetup {
    using FixedPointMathLib for uint256;

    function setUp() public virtual override {
        super.setUp();
    }

    function test() public virtual {
        _test();

        assertEmptyCustodian({errorMargin: 10});
    }

    function _test() internal {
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
        // Governance is able to cancel the loan

        vm.warp(block.timestamp + bullet.ORIGINATION_PERIOD_DURATION());
        vm.prank(governance, governance);
        bullet.cancelLoan(true);

        requirePoolPhase(LoanTypes.PoolPhase.CANCELLED);

        // ####### Canceled phase #######
        // Lenders are able to withdraw with cancellation fee

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            uint256 withdrawnAmount = expectedWithdrawAmount(lender);
            if (withdrawnAmount > 0) {
                vm.prank(lender.account, lender.account);
                bullet.withdraw(i);
                assertBalance(lender.account, withdrawnAmount + lender.amountToWithdraw_BuildingPhase);
                if (i % 2 == 0) {
                    warpOneBlock();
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

    function expectedWithdrawAmount(TestLender memory lender) internal view returns (uint256) {
        uint256 lenderDepositedAmount = lender.amountToDeposit - lender.amountToWithdraw_BuildingPhase;

        if (lenderDepositedAmount == 0) return 0;

        uint256 tickCancellationFee = testTicks[lender.rate].cancellationFee;
        uint256 tickDepositedAmount = testTicks[lender.rate].depositedAmount;

        return
            (lenderDepositedAmount.mul(tickDepositedAmount + tickCancellationFee, ONE)).div(tickDepositedAmount, ONE);
    }
}
