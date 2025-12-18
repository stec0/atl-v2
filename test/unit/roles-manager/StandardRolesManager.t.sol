// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import '../../../src/common/roles-manager/interfaces/IStandardRolesManager.sol';
import '../../../src/common/roles-manager/StandardRolesManager.sol';

contract StandardRolesManagerTest is Test {
    address deployer = address(uint160(uint256(keccak256('DEPLOYER'))));
    address governance = address(uint160(uint256(keccak256('GOVERNANCE'))));

    address[] accounts;

    bytes32 DEFAULT_ADMIN_ROLE;
    bytes32 OPERATOR_ROLE;
    bytes32 BORROWER_ROLE;
    bytes32 REPAYER_ROLE;
    bytes32 LENDER_ROLE;
    bytes32 NOT_ALLOWED_LENDER_ROLE;
    bytes32 LENDER_ALLOWER_ROLE;

    event RestrictionsToggled(bool restrictionsEnabled);

    StandardRolesManager manager;

    function setUp() public virtual {
        vm.label(deployer, 'deployer');
        vm.label(governance, 'governance');

        vm.prank(deployer);
        manager = new StandardRolesManager(governance);

        vm.prank(governance);
        manager.toggleRestrictions();

        DEFAULT_ADMIN_ROLE = manager.DEFAULT_ADMIN_ROLE();
        OPERATOR_ROLE = manager.OPERATOR_ROLE();
        BORROWER_ROLE = manager.BORROWER_ROLE();
        REPAYER_ROLE = manager.REPAYER_ROLE();
        LENDER_ROLE = manager.LENDER_ROLE();
        NOT_ALLOWED_LENDER_ROLE = manager.NOT_ALLOWED_LENDER_ROLE();
        LENDER_ALLOWER_ROLE = manager.LENDER_ALLOWER_ROLE();

        vm.label(address(manager), 'StandardRolesManager');
    }

    function testToggleRestrictions() public {
        vm.expectEmit(true, true, true, true);
        emit RestrictionsToggled(true);
        vm.prank(governance);
        manager.toggleRestrictions();

        assertTrue(manager.lenderRestrictionsEnabled());

        vm.expectEmit(true, true, true, true);
        emit RestrictionsToggled(false);
        vm.prank(governance);
        manager.toggleRestrictions();

        assertFalse(manager.lenderRestrictionsEnabled());
    }

    function testIsLenderRestrictionsDisabled() public {
        address account = address(1);
        assertTrue(manager.isLender(account));
    }

    function testIsLenderRestrictionsDisabledNotAllowed() public {
        address account = address(1);

        vm.prank(governance);
        manager.grantRole(NOT_ALLOWED_LENDER_ROLE, account);

        assertFalse(manager.isLender(account));
    }

    function testIsLenderRestrictionsEnabled() public {
        vm.prank(governance);
        manager.toggleRestrictions();

        assertTrue(manager.lenderRestrictionsEnabled());

        address account = address(1);
        assertFalse(manager.isLender(account));
    }

    function testIsLenderRestrictionsEnabledWithLenderRole() public {
        vm.prank(governance);
        manager.toggleRestrictions();

        assertTrue(manager.lenderRestrictionsEnabled());

        address account = address(1);

        address lenderAllower = address(2);

        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);

        vm.prank(lenderAllower);
        manager.grantRole(LENDER_ROLE, account);

        assertTrue(manager.isLender(account));
    }

    function testIsLenderRestrictionsEnabledWithLenderRoleButNotAllowed() public {
        vm.prank(governance);
        manager.toggleRestrictions();

        assertTrue(manager.lenderRestrictionsEnabled());

        address account = address(1);

        vm.prank(governance);
        manager.grantRole(NOT_ALLOWED_LENDER_ROLE, account);

        address lenderAllower = address(2);

        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);

        vm.prank(lenderAllower);
        manager.grantRole(LENDER_ROLE, account);

        assertFalse(manager.isLender(account));
    }

    function testLenderRoleGrantingByDefaultAdminRevert() public {
        address account = address(1);

        vm.prank(governance);
        vm.expectRevert(
            'AccessControl: account 0x6ebff5da578c5dcee8bdf361c569f9ea4ee64771 is missing role 0xfb62be734ce7ff60b62ac6fcd95f207f6358c321ee761425e014ef199bbf3754'
        );
        manager.grantRole(LENDER_ROLE, account);

        assertFalse(manager.hasRole(LENDER_ROLE, account));
    }

    function testLenderRoleGrantingByLenderAllower() public {
        address account = address(1);

        address lenderAllower = address(2);

        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);

        vm.prank(lenderAllower);
        manager.grantRole(LENDER_ROLE, account);

        assertTrue(manager.hasRole(LENDER_ROLE, account));
    }

    function testOtherRolesGrantedByLenderAllowerRevert() public {
        address account = address(1);

        address lenderAllower = address(2);

        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);

        vm.prank(lenderAllower);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000002 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.grantRole(OPERATOR_ROLE, account);

        vm.prank(lenderAllower);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000002 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.grantRole(BORROWER_ROLE, account);

        vm.prank(lenderAllower);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000002 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.grantRole(REPAYER_ROLE, account);

        vm.prank(lenderAllower);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000002 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.grantRole(NOT_ALLOWED_LENDER_ROLE, account);

        vm.prank(lenderAllower);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000002 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.grantRole(LENDER_ALLOWER_ROLE, account);

        assertFalse(manager.hasRole(LENDER_ROLE, account));
    }

    function testGrantGovernanceRoleRevert() public {
        address account = address(1);

        vm.prank(governance);
        vm.expectRevert(IRolesManager.WRONG_INPUT.selector);
        manager.grantRole(DEFAULT_ADMIN_ROLE, account);
    }

    function testBatchGrantGovernanceRoleRevert() public {
        accounts.push(address(1));

        vm.prank(governance);
        vm.expectRevert(IRolesManager.WRONG_INPUT.selector);
        manager.batchGrantRole(DEFAULT_ADMIN_ROLE, accounts);
    }

    function testSelfRevokeGovernanceRoleRevert() public {
        vm.prank(governance);
        vm.expectRevert(IRolesManager.GOVERNANCE_CANNOT_SELF_REVOKE.selector);
        manager.revokeRole(DEFAULT_ADMIN_ROLE, governance);
    }

    function testSelfBatchRevokeGovernanceRoleRevert() public {
        accounts.push(governance);

        vm.prank(governance);
        vm.expectRevert(IRolesManager.GOVERNANCE_CANNOT_SELF_REVOKE.selector);
        manager.batchRevokeRole(DEFAULT_ADMIN_ROLE, accounts);
    }

    function testProposeGovernanceRoleNotGovernanceRevert() public {
        address account = address(1);

        vm.prank(account);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000001 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.proposeGovernanceRole(account);
    }

    function testProposeGovernanceRoleToGovernanceAccountRevert() public {
        vm.prank(governance);
        vm.expectRevert(IRolesManager.WRONG_INPUT.selector);
        manager.proposeGovernanceRole(governance);
    }

    function testProposeGovernanceRole() public {
        address account = address(1);

        assertTrue(!manager._pendingGovernanceRoles(account));

        vm.prank(governance);
        manager.proposeGovernanceRole(account);

        assertTrue(manager._pendingGovernanceRoles(account));
    }

    function testAcceptGovernanceRoleNotProposedRevert() public {
        address account = address(1);

        vm.prank(account);
        vm.expectRevert(IRolesManager.CANNOT_ACCEPT_GOVERNANCE_ROLE.selector);
        manager.acceptGovernanceRole();
    }

    function testAcceptGovernanceRole() public {
        address account = address(1);

        assertTrue(!manager._pendingGovernanceRoles(account));
        assertTrue(!manager.isGovernance(account));

        vm.prank(governance);
        manager.proposeGovernanceRole(account);

        assertTrue(manager._pendingGovernanceRoles(account));
        assertTrue(!manager.isGovernance(account));

        vm.prank(account);
        manager.acceptGovernanceRole();

        assertTrue(!manager._pendingGovernanceRoles(account));
        assertTrue(manager.isGovernance(account));
    }

    function testMultipleAcceptGovernanceRoleRevert() public {
        address account = address(1);

        vm.prank(governance);
        manager.proposeGovernanceRole(account);

        vm.prank(account);
        manager.acceptGovernanceRole();

        vm.prank(account);
        vm.expectRevert(IRolesManager.CANNOT_ACCEPT_GOVERNANCE_ROLE.selector);
        manager.acceptGovernanceRole();
    }

    function testRenounceAdminRoleRevert() public {
        vm.prank(governance);
        vm.expectRevert(IRolesManager.GOVERNANCE_CANNOT_SELF_REVOKE.selector);
        manager.renounceRole(DEFAULT_ADMIN_ROLE, governance);
    }

    function testRevokeDeployerNotFromGovernanceRevert() public {
        address account = address(1);

        vm.prank(account);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000001 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        manager.revokeDeployer();
    }

    function testRevokeDeployer() public {
        assertTrue(manager.isGovernance(deployer));

        vm.prank(governance);
        manager.revokeDeployer();

        assertTrue(!manager.isGovernance(deployer));
    }
}
