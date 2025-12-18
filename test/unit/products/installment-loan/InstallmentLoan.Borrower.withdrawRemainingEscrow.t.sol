// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract InstallmentLoanBorrowerWithdrawRemainingEscrowTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanBorrowerWithdrawRemainingEscrowTest contract');
    }

    function testWithdrawEscrowCancellationFeeNotBorrowerRevert() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        installmentLoanB.withdrawRemainingEscrow(governance);
    }

    function testWithdrawEscrowCancellationFeeWrongPhaseRevert() public {
        assertEq(uint256(installmentLoanB.poolPhase()), uint256(LoanTypes.PoolPhase.INACTIVE));

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationFeeZeroAmountRevert() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        skip(installmentLoanB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        installmentLoanB.enableOriginationPhase();

        skip(installmentLoanB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        installmentLoanB.cancelLoan(true);

        vm.prank(borrower, borrower);
        installmentLoanB.withdrawRemainingEscrow(borrower);

        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_CANCELLATION_FEE_TO_WITHDRAW.selector);
        installmentLoanB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationSuccess() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        skip(installmentLoanB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        installmentLoanB.enableOriginationPhase();

        skip(installmentLoanB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        installmentLoanB.cancelLoan(true);

        uint256 expectedEscrowedAmount = cancellationFeePc.mul(targetOriginationAmount, ONE);
        assertEq(uint256(installmentLoanB.cancellationFeeEscrow()), expectedEscrowedAmount);

        vm.prank(borrower, borrower);
        vm.expectEmit(true, false, false, true);
        emit EscrowWithdrawn(address(installmentLoanB), expectedEscrowedAmount);
        installmentLoanB.withdrawRemainingEscrow(borrower);

        assertEq(uint256(installmentLoanB.cancellationFeeEscrow()), 0);
    }
}
