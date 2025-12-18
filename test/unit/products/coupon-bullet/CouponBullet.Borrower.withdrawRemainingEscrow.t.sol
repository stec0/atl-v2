// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract CouponBulletWithdrawRemainingEscrowTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletWithdrawRemainingEscrowTest contract');
    }

    function testWithdrawEscrowCancellationFeeNotBorrowerRevert() public {
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        vm.prank(governance, governance);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        couponBulletB.withdrawRemainingEscrow(governance);
    }

    function testWithdrawEscrowCancellationFeeWrongPhaseRevert() public {
        assertEq(uint256(couponBulletB.poolPhase()), uint256(LoanTypes.PoolPhase.INACTIVE));

        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationFeeZeroAmountRevert() public {
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        skip(couponBulletB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        couponBulletB.enableOriginationPhase();

        skip(couponBulletB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        couponBulletB.cancelLoan(true);

        vm.prank(borrower, borrower);
        couponBulletB.withdrawRemainingEscrow(borrower);

        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_CANCELLATION_FEE_TO_WITHDRAW.selector);
        couponBulletB.withdrawRemainingEscrow(borrower);
    }

    function testWithdrawEscrowCancellationSuccess() public {
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        skip(couponBulletB.BOOK_BUILDING_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        couponBulletB.enableOriginationPhase();

        skip(couponBulletB.ORIGINATION_PERIOD_DURATION() + 1);
        vm.prank(governance, governance);
        couponBulletB.cancelLoan(true);

        uint256 expectedEscrowedAmount = uint256(0.02 ether).mul(uint256(10 ether), ONE);
        assertEq(uint256(couponBulletB.cancellationFeeEscrow()), expectedEscrowedAmount);

        vm.prank(borrower, borrower);
        vm.expectEmit(true, false, false, true);
        emit EscrowWithdrawn(address(couponBulletB), expectedEscrowedAmount);
        couponBulletB.withdrawRemainingEscrow(borrower);

        assertEq(uint256(couponBulletB.cancellationFeeEscrow()), 0);
    }
}
