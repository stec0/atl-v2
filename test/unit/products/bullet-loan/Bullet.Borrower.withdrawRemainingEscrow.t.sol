// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract BulletBorrowerWithdrawRemainingEscrowTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletBorrowerWithdrawRemainingEscrowTest contract');
    }

    function testWithdrawEscrowCancellationFeeNotBorrowerRevert() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        bulletB.withdrawRemainingEscrow(governance);
    }

    function testWithdrawEscrowCancellationFeeWrongPhaseRevert() public {
        assertEq(uint256(bulletB.poolPhase()), uint256(LoanTypes.PoolPhase.INACTIVE));

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        bulletB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationFeeZeroAmountRevert() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        skip(bulletB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        bulletB.enableOriginationPhase();

        skip(bulletB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        bulletB.cancelLoan(true);

        vm.prank(borrower, borrower);
        bulletB.withdrawRemainingEscrow(borrower);

        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_CANCELLATION_FEE_TO_WITHDRAW.selector);
        bulletB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationSuccess() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        skip(bulletB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        bulletB.enableOriginationPhase();

        skip(bulletB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        bulletB.cancelLoan(true);

        uint256 expectedEscrowedAmount = cancellationFeePc.mul(targetOriginationAmount, ONE);
        assertEq(uint256(bulletB.cancellationFeeEscrow()), expectedEscrowedAmount);

        vm.prank(borrower, borrower);
        vm.expectEmit(true, false, false, true);
        emit EscrowWithdrawn(address(bulletB), expectedEscrowedAmount);
        bulletB.withdrawRemainingEscrow(borrower);

        assertEq(uint256(bulletB.cancellationFeeEscrow()), 0);
    }
}
