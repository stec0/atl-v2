// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract CouponBulletBorrowerEnableBookBuildingPhaseTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletBorrowerEnableBookBuildingPhaseTest contract');
    }

    function testEnableBookBuildingPhasePermissionedBorrower() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        couponBulletB.enableBookBuildingPhase();
    }

    function testEnableBookBuildingPhaseOnlyAllowedInactivePhase() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        couponBulletA.enableBookBuildingPhase();
    }

    function testEnableBookBuildingPhase() public {
        assertEq(uint256(couponBulletB.poolPhase()), uint256(LoanTypes.PoolPhase.INACTIVE));

        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        uint256 expectedEscrowedAmount = poolBConfigs.cancellationFeePc.mul(uint256(targetOriginationAmount), ONE);
        vm.expectEmit(false, false, false, true);
        emit BookBuildingPhaseEnabled(address(couponBulletB), expectedEscrowedAmount);
        couponBulletB.enableBookBuildingPhase();
        assertEq(uint256(couponBulletB.poolPhase()), uint256(LoanTypes.PoolPhase.BOOK_BUILDING));
    }
}
