// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';

contract BulletLenderTransfreFromTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletLenderTransfreFromTest contract');
    }

    function testUnableToTransferUnlessOperatorWithTransferFrom() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(bulletA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        bulletA.transferFrom(lenderOne, lenderTwo, 0);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFrom() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(bulletA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        bulletA.safeTransferFrom(lenderOne, lenderTwo, 0);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFromDifferentSignature() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(bulletA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        bulletA.safeTransferFrom(lenderOne, lenderTwo, 0, '');

        bytes32 OPERATOR_ROLE = rolesManagerA.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManagerA.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(bulletA));
        assertTrue(rolesManagerA.isOperator(lenderOne));

        vm.prank(lenderOne);
        bulletA.transferFrom(lenderOne, lenderTwo, 0);

        assertEq(bulletA.ownerOf(0), lenderTwo);
    }

    function testSuccesfulTransferForOperatorRole() public {
        vm.prank(lenderOne);
        bulletA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(bulletA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        bytes32 OPERATOR_ROLE = rolesManagerA.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManagerA.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(bulletA));
        assertTrue(rolesManagerA.isOperator(lenderOne));

        vm.prank(lenderOne);
        bulletA.transferFrom(lenderOne, lenderTwo, 0);

        assertEq(bulletA.ownerOf(0), lenderTwo);
    }
}
