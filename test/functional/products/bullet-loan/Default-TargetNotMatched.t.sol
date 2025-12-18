// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import './Setup.sol';

contract BulletDefaultWithTargetOriginationNotMatchedTest is FunctionalSetup {
    using FixedPointMathLib for uint256;

    bytes32[] proof;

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

        vm.prank(governance);
        bullet.withdrawFees();

        assertBalance(borrower.account, borrower.initialBalance + borrowedAmount - borrowingFee);
        assertBalance(address(feesController), borrowingFee);
        requirePoolPhase(LoanTypes.PoolPhase.ISSUED);

        // ####### Issued phase #######
        // Part of unmatched funds are withdrawn
        // Loan duration has passes but borrower does not repay

        partiallyWithdrawUnmatchedFunds_default();

        vm.roll(block.number + 30);
        vm.warp(block.timestamp + 1000);

        // ####### Default phase #######
        // Governance defaults the pool

        vm.startPrank(governance, governance);
        ManagedNonStandardRepaymentModule nonStandardRepayment = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(bullet)
        );
        rolesManager.linkContractToPool(address(nonStandardRepayment), instanceId);
        rolesManager.grantRole(rolesManager.OPERATOR_ROLE(), address(nonStandardRepayment));
        bullet.startNonStandardProcedure(address(nonStandardRepayment), bullet.NON_STANDARD_MIN_TIMELOCK_DELAY());
        skip(bullet.NON_STANDARD_MIN_TIMELOCK_DELAY());
        bullet.executeTimelock();
        nonStandardRepayment.toggleActivateModule();
        vm.stopPrank();

        requirePoolPhase(LoanTypes.PoolPhase.NON_STANDARD);

        // ####### Withdraw phase #######
        // Lenders withdraw their remaining funds

        bytes32 leaf = keccak256(abi.encode(0, 1 ether));
        proof.push(leaf);
        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            if (shouldLenderWithdraw(lender)) {
                vm.startPrank(lender.account, lender.account);
                bullet.approve(address(nonStandardRepayment), i);
                nonStandardRepayment.withdraw(i, 0, proof);
                vm.stopPrank();
                if (i % 2 == 0) {
                    warpOneBlock();
                }
            }
        }

        for (uint256 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];
            assertBalance(lender.account, lender.initialBalance - expectedLenderBorrowedAmount(lender));
        }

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

    function shouldLenderWithdraw(TestLender memory lender) internal view returns (bool) {
        uint256 lenderBorrowedAmount = expectedLenderBorrowedAmount(lender);

        if (lenderBorrowedAmount == 0) {
            if (lender.shouldWithdrawNonborrowedFunds) return false;
        }
        return true;
    }
}
