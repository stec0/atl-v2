// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';

import '../../../src/common/custodian/PoolCustodian.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/common/roles-manager/interfaces/IManaged.sol';
import '../mocks/FreeERC20.sol';

contract NeutralCustodianTest is DSTest {
    StdStorage internal stdstore;
    Vm vm = Vm(HEVM_ADDRESS);

    event Deposited(uint256 amount, address from, address adapter, address yieldProvider);
    event Withdrawn(uint256 amount, address to, address adapter, address yieldProvider);
    event RolesManagerUpdated(address indexed rolesManager);

    address deployer = address(uint160(uint256(keccak256('DEPLOYER'))));
    address governance = address(uint160(uint256(keccak256('GOVERNANCE'))));
    address pool = address(uint160(uint256(keccak256('POOL'))));

    FreeERC20 token;
    PoolCustodian custodian;
    CentralRolesManager rolesManager;

    function setUp() public {
        vm.label(address(this), 'NeutralCustodianTest Contract');
        vm.label(deployer, 'deployer');
        vm.label(governance, 'governance');
        vm.label(pool, 'pool');

        vm.startPrank(deployer);

        token = new FreeERC20();
        vm.label(address(token), 'Token contract');
        token.mint(pool, 1 ether);

        rolesManager = new CentralRolesManager(governance);

        custodian = new PoolCustodian(rolesManager, ERC20(token));
        vm.label(address(custodian), 'Custodian contract');

        vm.stopPrank();

        vm.startPrank(governance);
        rolesManager.toggleRestrictionsForPool('pool');
        rolesManager.grantRole(rolesManager.PRODUCT_FACTORY_ROLE(), governance);
        vm.stopPrank();
    }

    function testDeployPoolCustodianWrongRolesManagerRevert() public {
        address wrongAddress = address(1);
        vm.mockCall(wrongAddress, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(false));
        vm.expectRevert(IManaged.WRONG_INPUT.selector);
        new PoolCustodian(CentralRolesManager(wrongAddress), ERC20(token));
    }

    function testDeployPoolCustodianZeroTokenRevert() public {
        vm.expectRevert(IManaged.ZERO_ADDRESS_NOT_ALLOWED.selector);
        new PoolCustodian(rolesManager, ERC20(address(0)));
    }

    function testDeploymentPoolCustodian() public {
        assertEq(address(custodian.token()), address(token));
        assertEq(address(custodian.getRolesManager()), address(rolesManager));
    }

    function testDepositNotPoolRolePoolCustodian() public {
        vm.expectRevert(abi.encodeWithSelector(IPoolCustodian.ONLY_POOL.selector, pool, address(0)));
        vm.prank(pool);
        custodian.deposit(1 ether, pool);
    }

    function testWithdrawNotPoolRolePoolCustodian() public {
        vm.expectRevert(abi.encodeWithSelector(IPoolCustodian.ONLY_POOL.selector, pool, address(0)));
        vm.prank(pool);
        custodian.withdraw(1 ether, pool);
    }

    function testExceptionalDepositNotAdminPoolCustodianRevert() public {
        token.mint(deployer, 1 ether);
        assertEq(token.balanceOf(deployer), 1 ether);
        assertEq(custodian.depositedBalance(), 0);

        vm.startPrank(deployer);
        token.approve(address(custodian), 0.8 ether);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        custodian.exceptionalDeposit(0.8 ether);
        vm.stopPrank();
    }

    function testDepositNeutralCustodian() public {
        vm.prank(governance);
        custodian.initializePool(pool);

        assertEq(token.balanceOf(pool), 1 ether);
        assertEq(custodian.depositedBalance(), 0);

        vm.startPrank(pool);
        token.approve(address(custodian), 1 ether);
        vm.expectEmit(true, true, false, true);
        emit Deposited(1 ether, pool, address(0), address(0));
        custodian.deposit(1 ether, pool);
        vm.stopPrank();

        assertEq(token.balanceOf(pool), 0);
        assertEq(custodian.depositedBalance(), 1 ether);
    }

    function testExceptionalDepositNeutralCustodian() public {
        token.mint(governance, 1 ether);
        assertEq(token.balanceOf(governance), 1 ether);
        assertEq(custodian.depositedBalance(), 0);

        vm.startPrank(governance);
        token.approve(address(custodian), 0.8 ether);
        vm.expectEmit(true, true, true, true);
        emit Deposited(0.8 ether, governance, address(0), address(0));
        custodian.exceptionalDeposit(0.8 ether);
        vm.stopPrank();

        assertEq(token.balanceOf(governance), 0.2 ether);
        assertEq(custodian.depositedBalance(), 0.8 ether);
    }

    function testWithdrawNeutralCustodian() public {
        vm.prank(governance);
        custodian.initializePool(pool);

        vm.startPrank(pool);
        token.approve(address(custodian), 1 ether);
        custodian.deposit(1 ether, pool);

        assertEq(token.balanceOf(pool), 0);
        assertEq(custodian.depositedBalance(), 1 ether);

        vm.expectEmit(true, true, false, true);
        emit Withdrawn(1 ether, pool, address(0), address(0));
        custodian.withdraw(1 ether, pool);

        vm.stopPrank();

        assertEq(token.balanceOf(pool), 1 ether);
        assertEq(custodian.depositedBalance(), 0);
    }

    function testSupportsInterfaceNeutralCustodian() public {
        assertTrue(custodian.supportsInterface(type(IPoolCustodian).interfaceId));
    }

    function testInitializePoolZeroAddressRevert() public {
        vm.prank(governance);
        vm.expectRevert(IManaged.ZERO_ADDRESS_NOT_ALLOWED.selector);
        custodian.initializePool(address(0));
    }

    function testCannotInitializePoolTwiceRevert() public {
        vm.prank(governance);
        custodian.initializePool(pool);

        assertEq(custodian.pool(), pool);

        vm.prank(governance);
        vm.expectRevert(abi.encodeWithSelector(IPoolCustodian.POOL_ALREADY_INITIALIZED.selector, pool));
        custodian.initializePool(address(12357));
    }

    function testUpdateRolesWrongAddressRevert() public {
        address wrongAddress = address(1);
        vm.mockCall(wrongAddress, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(false));

        vm.prank(governance);
        vm.expectRevert(IManaged.WRONG_INPUT.selector);
        custodian.updateRolesManager(wrongAddress);
    }

    function testUpdateRolesManagerSuccess() public {
        assert(custodian.rolesManager() == rolesManager);
        address _rolesManager = address(1);
        vm.mockCall(_rolesManager, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(true));
        vm.prank(governance);
        vm.expectEmit(true, true, true, true);
        emit RolesManagerUpdated(_rolesManager);
        custodian.updateRolesManager(_rolesManager);
        assert(address(custodian.rolesManager()) == _rolesManager);
    }
}
