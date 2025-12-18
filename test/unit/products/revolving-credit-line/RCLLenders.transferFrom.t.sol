// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderTranserFromTest is RevolvingCreditLineDeployment {
    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'RCLLenderTranserFromTest contract');
    }

    function testUnableToTransferUnlessOperatorWithTransferFrom() public {
        vm.prank(lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderOne);
        assertFalse(rolesManager.isOperator(lenderOne));

        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        revolvingCreditLineInstance.transferFrom(lenderOne, lenderTwo, 0);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFrom() public {
        vm.prank(lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderOne);
        assertFalse(rolesManager.isOperator(lenderOne));

        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        revolvingCreditLineInstance.safeTransferFrom(lenderOne, lenderTwo, 0);
    }

    function testSuccesfulTransferForOperatorRole() public {
        vm.prank(lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderOne);
        assertFalse(rolesManager.isOperator(lenderOne));

        bytes32 OPERATOR_ROLE = rolesManager.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManager.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(revolvingCreditLineInstance));
        assertTrue(rolesManager.isOperator(lenderOne));

        vm.prank(lenderOne);
        revolvingCreditLineInstance.transferFrom(lenderOne, lenderTwo, 0);

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderTwo);
    }

    function testUnableToTransferUnlessOperatorWithSafeTransferFromDifferentSignature() public {
        vm.prank(lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderOne);
        assertFalse(rolesManager.isOperator(lenderOne));

        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OPERATOR.selector);
        vm.prank(lenderOne);
        revolvingCreditLineInstance.safeTransferFrom(lenderOne, lenderTwo, 0, '');

        bytes32 OPERATOR_ROLE = rolesManager.OPERATOR_ROLE();
        vm.prank(governance);
        rolesManager.grantRole(OPERATOR_ROLE, lenderOne);

        vm.prank(address(revolvingCreditLineInstance));
        assertTrue(rolesManager.isOperator(lenderOne));

        vm.prank(lenderOne);
        revolvingCreditLineInstance.safeTransferFrom(lenderOne, lenderTwo, 0, '');

        assertEq(revolvingCreditLineInstance.ownerOf(0), lenderTwo);
    }
}
