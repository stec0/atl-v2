// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import '../../../src/common/roles-manager/CentralRolesManager.sol';

contract RolesManagerTest is Test {
    address deployer = address(uint160(uint256(keccak256('DEPLOYER'))));
    address governance = address(uint160(uint256(keccak256('GOVERNANCE'))));

    address[] accounts;

    address account = address(123456789);

    bytes32 DEFAULT_ADMIN_ROLE;
    bytes32 OPERATOR_ROLE;
    bytes32 BORROWER_ROLE;
    bytes32 REPAYER_ROLE;
    bytes32 LENDER_ROLE;
    bytes32 NOT_ALLOWED_LENDER_ROLE;
    bytes32 LENDER_ALLOWER_ROLE;
    bytes32 MANAGER_ROLE;

    string poolA;
    string poolB;
    address associatedAddressToPoolA;
    address associatedAddressToPoolB;

    event RestrictionsToggled(bool restrictionsEnabled);

    CentralRolesManager manager;

    function setUp() public virtual {
        vm.label(deployer, 'deployer');
        vm.label(governance, 'governance');

        vm.prank(deployer);
        manager = new CentralRolesManager(governance);
        vm.label(address(manager), 'RolesManager');

        vm.prank(governance);
        DEFAULT_ADMIN_ROLE = manager.DEFAULT_ADMIN_ROLE();
        OPERATOR_ROLE = manager.OPERATOR_ROLE();
        BORROWER_ROLE = manager.BORROWER_ROLE();
        REPAYER_ROLE = manager.REPAYER_ROLE();
        LENDER_ROLE = manager.LENDER_ROLE();
        NOT_ALLOWED_LENDER_ROLE = manager.NOT_ALLOWED_LENDER_ROLE();
        LENDER_ALLOWER_ROLE = manager.LENDER_ALLOWER_ROLE();
        MANAGER_ROLE = manager.MANAGER_ROLE();

        poolA = 'PoolA';
        poolB = 'PoolB';
        associatedAddressToPoolA = address(123);
        associatedAddressToPoolB = address(123456);

        // set pool addresses
        vm.prank(governance, governance);
        manager.linkContractToPool(associatedAddressToPoolA, poolA);
    }

    function testToggleLenderRestrictionsForPool() public {
        assertTrue(!manager.poolSpecificRestrictionsDisabled(poolA));
        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        assertTrue(manager.poolSpecificRestrictionsDisabled(poolA));

        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        assertTrue(!manager.poolSpecificRestrictionsDisabled(poolA));
    }

    function testTogglePerPoolManagementForLenders() public {
        // Testing roles for all view functions, calling from the associated address and not
        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));

        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));

        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));

        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));
    }

    function testTogglePerPoolManagementForOperator() public {
        assertFalse(manager.isOperator(account));
        assertFalse(manager.isOperator(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isOperator(account));

        vm.prank(governance);
        manager.grantRole(OPERATOR_ROLE, account);

        assertFalse(manager.isOperator(account));
        assertTrue(manager.isOperator(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isOperator(account));

        vm.prank(governance);
        manager.togglePoolSpecificOperator(poolA);

        assertFalse(manager.isOperator(account));
        assertFalse(manager.isOperator(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isOperator(account));

        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(OPERATOR_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isOperator(account));
        assertTrue(manager.isOperator(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isOperator(account));
    }

    function testLenderNotAllowedForPool() public {
        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));

        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(NOT_ALLOWED_LENDER_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));
    }

    function testLenderNotAllowedWhenLenderRestrictionsForPoolEnabled() public {
        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));

        // set lender role to pool specific
        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));

        // disable lender restriction on the specific pool
        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));
    }

    function testLenderAllowedForPoolViaRestrictionsDisabled() public {
        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));
    }

    function testLenderAllowedForPoolViaRoleAssignmentForPool() public {
        vm.prank(governance);
        manager.toggleRestrictionsForPool(poolA);

        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(LENDER_ROLE, poolA));
        manager.grantRole(role, account);

        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));
    }

    function testOperatorAllowedForPool() public {
        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(OPERATOR_ROLE, poolA));
        manager.grantRole(role, account);

        vm.prank(governance);
        manager.togglePoolSpecificOperator(poolA);

        assertFalse(manager.isOperator(account));
        assertTrue(manager.isOperator(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isOperator(account));
    }

    function testBorrowerAllowedForPoolOnlyFromAssociatedPoolAddress() public {
        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isBorrower(account));
        assertTrue(manager.isBorrower(account, poolA));
        vm.prank(associatedAddressToPoolB);
        assertFalse(manager.isBorrower(account));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isBorrower(account));
    }

    function testBorrowerAllowedSharedRoleManagerNoEffect() public {
        vm.prank(governance);
        manager.grantRole(BORROWER_ROLE, account);

        assertFalse(manager.isBorrower(account));
        assertFalse(manager.isBorrower(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isBorrower(account));
    }

    function testRepayerAllowedForPoolOnlyFromAssociatedPoolAddress() public {
        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(REPAYER_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isRepayer(account));
        assertTrue(manager.isRepayer(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isRepayer(account));
        vm.prank(associatedAddressToPoolB);
        assertFalse(manager.isRepayer(account));
    }

    function testRepayerAllowedSharedRoleManagerNoEffect() public {
        vm.prank(governance);
        manager.grantRole(REPAYER_ROLE, account);

        assertFalse(manager.isRepayer(account));
        assertFalse(manager.isRepayer(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isRepayer(account));
    }

    function testManagerAllowedForPoolOnlyFromAssociatedPoolAddress() public {
        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(MANAGER_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isManager(account));
        assertTrue(manager.isManager(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isManager(account));
        vm.prank(associatedAddressToPoolB);
        assertFalse(manager.isManager(account));
    }

    function testManagerAllowedSharedRoleManagerNoEffect() public {
        vm.prank(governance);
        manager.grantRole(MANAGER_ROLE, account);

        assertFalse(manager.isManager(account));
        assertFalse(manager.isManager(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isManager(account));
    }

    function testLenderAllowerRoleForPoolCanAssignLenderRolePerPool() public {
        address lenderAllower = address(123456789123456789);
        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);

        assertFalse(manager.isLender(account));
        assertFalse(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertFalse(manager.isLender(account));

        // enable lender restriction on pool level
        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        vm.prank(lenderAllower);
        bytes32 role = keccak256(abi.encodePacked(LENDER_ROLE, poolA));
        manager.grantRole(role, account);

        assertFalse(manager.isLender(account));
        assertTrue(manager.isLender(account, poolA));
        vm.prank(associatedAddressToPoolA);
        assertTrue(manager.isLender(account));
    }

    function testGrantRoleAsNonGovernanceAccountReverts() public {
        address notGovernanceAddress = address(1);
        vm.expectRevert(
            'AccessControl: account 0x0000000000000000000000000000000000000001 is missing role 0x0000000000000000000000000000000000000000000000000000000000000000'
        );
        vm.prank(notGovernanceAddress);
        bytes32 role = keccak256(abi.encodePacked(LENDER_ALLOWER_ROLE, poolA));
        manager.grantRole(role, account);
    }

    function testBatchGrantRoleForPoolAndRevoke() public {
        vm.prank(governance);
        manager.togglePoolSpecificLender(poolA);

        vm.prank(governance);
        manager.grantRole(LENDER_ALLOWER_ROLE, governance);

        for (uint160 i; i < 10; i++) {
            accounts.push(address(i));
            vm.prank(associatedAddressToPoolA, associatedAddressToPoolA);
            assertFalse(manager.isLender(address(i)));
        }

        vm.prank(governance);
        bytes32 role = keccak256(abi.encodePacked(LENDER_ROLE, poolA));
        manager.batchGrantRole(role, accounts);

        for (uint160 i; i < 10; i++) {
            vm.prank(associatedAddressToPoolA, associatedAddressToPoolA);
            assertTrue(manager.isLender(address(i)));
        }

        vm.prank(governance);
        manager.batchRevokeRole(role, accounts);

        for (uint160 i; i < 10; i++) {
            vm.prank(associatedAddressToPoolA, associatedAddressToPoolA);
            assertFalse(manager.isLender(address(i)));
        }
    }
}
