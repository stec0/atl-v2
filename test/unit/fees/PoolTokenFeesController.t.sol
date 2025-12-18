// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import '../../../src/common/fees/PoolTokenFeesController.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/common/custodian/PoolCustodian.sol';
import '../../../src/interfaces/IPool.sol';
import '../mocks/FreeERC20.sol';

contract PoolTokenFeeControllerTest is Test {
    using FixedPointMathLib for uint256;
    using stdStorage for StdStorage;

    address pool = address(11);
    address governance = address(2);
    address lender = address(3);

    uint256 ONE;

    uint256 withdrawalFeesRate = 0.001 ether;
    uint256 exitFeesInflectionThreshold = 0.6 ether;
    uint256 exitFeesMinRate = 0.02 ether;
    uint256 exitFeesInflectionRate = 0.05 ether;
    uint256 exitFeesMaxRate = 0.2 ether;
    uint256 borrowingFeesRate = 0.001 ether;
    uint256 interestFeesRate = 0.01 ether;

    CentralRolesManager rolesManager;
    PoolTokenFeesController feesController;
    PoolCustodian custodian;
    FreeERC20 token;

    event WithdrawalFeesRegistered(address token, uint256 amount);
    event ExitFeesRegistered(address token, uint256 amount, uint256 rate);
    event BorrowingFeesRegistered(address token, uint256 amount);
    event InterestFeesRegistered(address token, uint256 amount);
    event FeesWithdrawn(address token, uint256 amount, address to);
    event PoolInitialized(address managedPool);

    function setUp() public {
        vm.label(address(this), 'PoolTokenFeesController tests');
        rolesManager = new CentralRolesManager(governance);
        token = new FreeERC20();

        custodian = new PoolCustodian(rolesManager, token);

        vm.etch(pool, address(custodian).code); // mock that custodian is a contract
        vm.mockCall(pool, abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        vm.mockCall(pool, abi.encodeWithSelector(IPool.getLoanDuration.selector), abi.encode(1 hours));

        feesController = new PoolTokenFeesController(
            rolesManager,
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        vm.prank(governance);
        feesController.initializePool(pool);

        ONE = feesController.ONE();
        FixedPointMathLib.setDenominator(ONE);
    }

    function testWithdrawalFeesNotPoolRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(abi.encodeWithSelector(PoolTokenFeesController.FC_ONLY_POOL.selector));
        feesController.registerWithdrawalFees(1 ether);
    }

    function testWithdrawFees() public {
        uint256 expectedFees = uint256(1 ether).mul(withdrawalFeesRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit WithdrawalFeesRegistered(address(token), expectedFees);
        feesController.registerWithdrawalFees(1 ether);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testExitFeesNotPoolRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(abi.encodeWithSelector(PoolTokenFeesController.FC_ONLY_POOL.selector));
        feesController.registerExitFees(1 ether, 1 hours);
    }

    function testExitFeesBeforeInflection() public {
        uint256 expectedFees = uint256(1 ether).mul(exitFeesMinRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(address(token), expectedFees, exitFeesMinRate);
        feesController.registerExitFees(1 ether, 1 hours);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testExitFeesAtInflection() public {
        uint256 expectedFees = uint256(1 ether).mul(exitFeesInflectionRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(address(token), expectedFees, exitFeesInflectionRate);
        feesController.registerExitFees(1 ether, 0.4 hours);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testExitFeesAfterInflection() public {
        uint256 expectedFees = uint256(1 ether).mul(exitFeesMaxRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(address(token), expectedFees, exitFeesMaxRate);
        feesController.registerExitFees(1 ether, 0);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testExitFeesZeroThresholdEarlyLoan() public {
        feesController = new PoolTokenFeesController(
            rolesManager,
            withdrawalFeesRate,
            0,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        vm.prank(governance);
        feesController.initializePool(pool);

        uint256 expectedFees = uint256(1 ether).mul(exitFeesInflectionRate);
        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(address(token), expectedFees, exitFeesInflectionRate);
        feesController.registerExitFees(1 ether, 1 hours);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testExitFeesZeroThresholdLateLoan() public {
        feesController = new PoolTokenFeesController(
            rolesManager,
            withdrawalFeesRate,
            0,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        vm.prank(governance);
        feesController.initializePool(pool);

        uint256 expectedFees = uint256(1 ether).mul(exitFeesMaxRate);
        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(address(token), expectedFees, exitFeesMaxRate);
        feesController.registerExitFees(1 ether, 0);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testBorrowFeesNotPoolRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(abi.encodeWithSelector(PoolTokenFeesController.FC_ONLY_POOL.selector));
        feesController.registerBorrowingFees(1 ether);
    }

    function testBorrowFees() public {
        uint256 expectedFees = uint256(1 ether).mul(borrowingFeesRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit BorrowingFeesRegistered(address(token), expectedFees);
        feesController.registerBorrowingFees(1 ether);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testRepayFeesNotPoolRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(abi.encodeWithSelector(PoolTokenFeesController.FC_ONLY_POOL.selector));
        feesController.registerInterestFees(1 ether);
    }

    function testRepayFees() public {
        uint256 expectedFees = uint256(1 ether).mul(interestFeesRate);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(address(token), expectedFees);
        feesController.registerInterestFees(1 ether);

        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);
    }

    function testWithdrawalFeesNotGovernanceRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        feesController.withdrawFees(address(0), 1 ether, lender);
    }

    function testWithdrawPartProtocolFees() public {
        vm.prank(pool, pool);
        feesController.registerWithdrawalFees(1 ether);

        uint256 expectedFees = uint256(1 ether).mul(withdrawalFeesRate);
        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);

        token.mint(pool, expectedFees);
        vm.prank(pool);
        token.transfer(address(feesController), expectedFees);

        vm.prank(governance, governance);
        vm.expectEmit(true, true, false, true);
        emit FeesWithdrawn(address(token), expectedFees - 1, governance);
        feesController.withdrawFees(address(0), expectedFees - 1, governance);

        assertTrue(feesController.getTotalFees(address(0)) == 1);
        assertEq(token.balanceOf(address(feesController)), 1);
        assertEq(token.balanceOf(governance), expectedFees - 1);
    }

    function testWithdrawFullProtocolFees() public {
        vm.prank(pool, pool);
        feesController.registerWithdrawalFees(1 ether);

        uint256 expectedFees = uint256(1 ether).mul(withdrawalFeesRate);
        assertTrue(feesController.getTotalFees(address(0)) == expectedFees);

        token.mint(pool, expectedFees);
        vm.prank(pool);
        token.transfer(address(feesController), expectedFees);

        vm.prank(governance, governance);
        vm.expectEmit(true, true, false, true);
        emit FeesWithdrawn(address(token), expectedFees, governance);
        feesController.withdrawFees(address(0), type(uint256).max, governance);

        assertTrue(feesController.getTotalFees(address(0)) == 0);
        assertEq(token.balanceOf(address(feesController)), 0);
        assertEq(token.balanceOf(governance), expectedFees);
    }

    function testInitialize() public {
        PoolTokenFeesController controller = new PoolTokenFeesController(
            rolesManager,
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );
        assertEq(address(controller.getManagedPool()), address(0));
        assertEq(controller.TOKEN(), address(0));
        assertEq(controller.LOAN_DURATION(), 0);

        vm.etch(pool, address(custodian).code); // mock that custodian is a contract
        vm.mockCall(pool, abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        vm.mockCall(pool, abi.encodeWithSelector(IPool.getLoanDuration.selector), abi.encode(1 hours));

        vm.expectEmit(true, true, true, true);
        emit PoolInitialized(pool);
        vm.prank(governance);
        controller.initializePool(pool);

        assertEq(address(controller.getManagedPool()), pool);
        assertEq(controller.TOKEN(), address(token));
        assertEq(controller.LOAN_DURATION(), 1 hours);
        assertEq(controller.ONE(), 10 ** token.decimals());
    }

    function testInitializeTwiceFails() public {
        vm.expectRevert(PoolTokenFeesController.FC_POOL_ALREADY_INITIALIZED.selector);
        vm.prank(governance);
        feesController.initializePool(address(12489372489375));
    }
}
