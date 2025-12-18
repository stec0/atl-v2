// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';

contract InstallmentLoanLenderTransfreFromTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanLenderTransfreFromTest contract');
    }

    function testUnableToTransferUnlessOperatorWithTransferFrom() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(installmentLoanA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        installmentLoanA.transferFrom(lenderOne, lenderTwo, 0);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFrom() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(installmentLoanA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        installmentLoanA.safeTransferFrom(lenderOne, lenderTwo, 0);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFromDifferentSignature() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(installmentLoanA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        vm.expectRevert(LoanErrors.LOAN_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        installmentLoanA.safeTransferFrom(lenderOne, lenderTwo, 0, '');

        bytes32 OPERATOR_ROLE = rolesManagerA.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManagerA.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(installmentLoanA));
        assertTrue(rolesManagerA.isOperator(lenderOne));

        vm.prank(lenderOne);
        installmentLoanA.transferFrom(lenderOne, lenderTwo, 0);

        assertEq(installmentLoanA.ownerOf(0), lenderTwo);
    }

    function testSuccesfulTransferForOperatorRole() public {
        vm.prank(lenderOne);
        installmentLoanA.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(installmentLoanA.ownerOf(0), lenderOne);
        assertFalse(rolesManagerA.isOperator(lenderOne));

        bytes32 OPERATOR_ROLE = rolesManagerA.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManagerA.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(installmentLoanA));
        assertTrue(rolesManagerA.isOperator(lenderOne));

        vm.prank(lenderOne);
        installmentLoanA.transferFrom(lenderOne, lenderTwo, 0);

        assertEq(installmentLoanA.ownerOf(0), lenderTwo);
    }
}
