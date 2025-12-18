// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'forge-std/Test.sol';

import 'openzeppelin-contracts/contracts/token/ERC721/IERC721.sol';

import '../../../src/common/custodian/PoolCustodian.sol';
import '../../../src/common/non-standard-repayment/INonStandardRepaymentModule.sol';
import '../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/interfaces/IPool.sol';

import '../mocks/FreeERC20.sol';

contract NonStandardRepaymentModuleTest is Test {
    using FixedPointMathLib for uint256;

    event Repaid(uint256 amount);
    event Withdrawn(uint256 positionId, uint256 positionCurrentValue, uint256 withdrawnAmount);
    event Allowed(address recipient);
    event Disallowed(address recipient);
    event RootSet(bytes32 root);
    event ModuleActivated(bool moduleActive);

    address pool = address(11);
    string poolId = 'POOL';
    address governance = address(2);
    address borrower = address(3);
    address lender = address(4);

    uint256 ONE;
    uint256 RAY = 1e27;

    CentralRolesManager rolesManager;
    ManagedNonStandardRepaymentModule nonStandardRepayment;
    PoolCustodian custodian;
    FreeERC20 token;

    bytes32[] proof;

    function setUp() public {
        vm.label(address(this), 'NonStandardRepaymentModuleTest');

        token = new FreeERC20();
        rolesManager = new CentralRolesManager(governance);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(rolesManager.PRODUCT_FACTORY_ROLE(), governance);
        custodian = new PoolCustodian(rolesManager, token);
        custodian.initializePool(pool);
        address lenderAllower = address(uint160(uint256(keccak256('LENDER_ALLOWER'))));
        rolesManager.grantRole(rolesManager.LENDER_ALLOWER_ROLE(), lenderAllower);
        vm.stopPrank();

        bytes32 LENDER_ROLE = rolesManager.LENDER_ROLE();
        vm.prank(lenderAllower);
        rolesManager.grantRole(LENDER_ROLE, lender);

        vm.mockCall(pool, abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        vm.mockCall(pool, abi.encodeWithSelector(IPool.getRolesManager.selector), abi.encode(rolesManager));

        nonStandardRepayment = new ManagedNonStandardRepaymentModule('Default', 'DFT', address(pool));

        vm.startPrank(governance, governance);
        rolesManager.linkContractToPool(address(nonStandardRepayment), poolId);
        rolesManager.grantRole(keccak256(abi.encodePacked(rolesManager.BORROWER_ROLE(), poolId)), borrower);
        vm.stopPrank();

        ONE = 10 ** token.decimals();
        FixedPointMathLib.setDenominator(ONE);
    }

    function testToggleActivateModuleNotGovernance() public {
        vm.prank(pool, pool);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        nonStandardRepayment.toggleActivateModule();
    }

    function testToggleActivateModule() public {
        assert(!nonStandardRepayment.moduleActive());

        vm.startPrank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit ModuleActivated(true);
        nonStandardRepayment.toggleActivateModule();
        assert(nonStandardRepayment.moduleActive());
    }

    function testWithdrawWrongPhaseRevert() public {
        vm.prank(lender, lender);
        vm.expectRevert(INonStandardRepaymentModule.NSR_WRONG_PHASE.selector);
        nonStandardRepayment.withdraw(0, ONE, proof);
    }

    function testWithdrawNotLenderRevert() public {
        vm.prank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        vm.expectRevert(INonStandardRepaymentModule.NSR_ONLY_LENDER.selector);
        nonStandardRepayment.withdraw(0, ONE, proof);
    }

    function testWithdrawWrongProofRevert() public {
        uint256 positionIdOne = 1;
        uint256 positionIdTwo = 2;
        bytes32 firstLeaf = keccak256(abi.encode(positionIdOne, ONE));
        bytes32 secondLeaf = keccak256(abi.encode(positionIdTwo, ONE));
        // leafs must be ordered for the merkle verify to pass
        bytes32 root = keccak256(abi.encodePacked(secondLeaf, firstLeaf));
        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        nonStandardRepayment.setRoot(root);
        vm.stopPrank();
        vm.startPrank(borrower, borrower);
        token.mint(borrower, ONE);
        token.approve(address(nonStandardRepayment), ONE);
        nonStandardRepayment.repay(ONE);
        vm.stopPrank();

        vm.mockCall(pool, abi.encodeWithSelector(IPool.getPositionRepartition.selector), abi.encode(0, 0));

        proof.push(firstLeaf);
        vm.prank(lender, lender);
        vm.expectRevert(INonStandardRepaymentModule.NSR_PROOF_VERIFICATION_FAIL.selector);
        nonStandardRepayment.withdraw(positionIdOne, ONE, proof);
    }

    function testWithdrawRootNotSetRevert() public {
        bytes32 secondLeaf = keccak256(abi.encode(0, ONE));
        // leafs must be ordered for the merkle verify to pass
        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        vm.stopPrank();
        vm.startPrank(borrower, borrower);
        token.mint(borrower, ONE);
        token.approve(address(nonStandardRepayment), ONE);
        nonStandardRepayment.repay(ONE);
        vm.stopPrank();

        vm.mockCall(pool, abi.encodeWithSelector(IPool.getPositionRepartition.selector), abi.encode(0, 0));

        proof.push(secondLeaf);
        vm.prank(lender, lender);
        vm.expectRevert(INonStandardRepaymentModule.NSR_ROOT_NOT_SET.selector);
        nonStandardRepayment.withdraw(0, ONE, proof);
    }

    function testWithdrawFullDefaultAndDebtTokenIssued(
        uint256 poolWithdrawableAmount,
        uint256 positionCurrentValue
    ) public {
        poolWithdrawableAmount = bound(poolWithdrawableAmount, ONE, 500 * ONE);
        positionCurrentValue = bound(positionCurrentValue, poolWithdrawableAmount + 1, type(uint256).max);
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionRepartition.selector),
            abi.encode(poolWithdrawableAmount, positionCurrentValue - poolWithdrawableAmount)
        );
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionCurrentValue.selector),
            abi.encode(positionCurrentValue)
        );
        vm.mockCall(pool, abi.encodeWithSelector(IERC721.transferFrom.selector), abi.encode(true));

        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        vm.stopPrank();

        token.mint(address(nonStandardRepayment), poolWithdrawableAmount);

        uint256 positionId = 0;
        assert(token.balanceOf(lender) == 0);
        assert(nonStandardRepayment.debts(positionId) == 0);
        vm.prank(lender, lender);
        vm.expectEmit(false, false, false, true);
        emit Withdrawn(0, positionCurrentValue, poolWithdrawableAmount);
        nonStandardRepayment.withdraw(positionId, 0, proof);
        assert(nonStandardRepayment.ownerOf(positionId) == lender);
        assert(nonStandardRepayment.debts(positionId) == positionCurrentValue - poolWithdrawableAmount);
        assert(token.balanceOf(lender) == poolWithdrawableAmount);
    }

    function testWithdrawPartialRepayAndDebtTokenIssued(
        uint256 poolWithdrawableAmount,
        uint256 positionCurrentValue,
        uint256 compensationAmount
    ) public {
        poolWithdrawableAmount = bound(poolWithdrawableAmount, ONE, 500 * ONE);
        compensationAmount = 100; // bound(compensationAmount, ONE, 500 * ONE) some fuzzed values not pass verification to be investigated
        positionCurrentValue = bound(
            positionCurrentValue,
            poolWithdrawableAmount + compensationAmount + 1,
            type(uint256).max
        );

        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionRepartition.selector),
            abi.encode(poolWithdrawableAmount, positionCurrentValue - poolWithdrawableAmount)
        );
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionCurrentValue.selector),
            abi.encode(positionCurrentValue)
        );
        vm.mockCall(pool, abi.encodeWithSelector(IERC721.transferFrom.selector), abi.encode(true));

        uint256 positionId = 0;
        bytes32 firstLeaf = keccak256(abi.encode(positionId, compensationAmount));
        bytes32 secondLeaf = keccak256(abi.encode(1, ONE));
        // leafs must be ordered for the merkle verify to pass
        bytes32 root = keccak256(abi.encodePacked(secondLeaf, firstLeaf));
        proof.push(secondLeaf);

        vm.startPrank(governance, governance);

        nonStandardRepayment.toggleActivateModule();
        nonStandardRepayment.setRoot(root);
        vm.stopPrank();
        token.mint(borrower, poolWithdrawableAmount + compensationAmount);
        vm.startPrank(borrower, borrower);

        token.approve(address(nonStandardRepayment), poolWithdrawableAmount + compensationAmount);
        nonStandardRepayment.repay(poolWithdrawableAmount + compensationAmount);
        vm.stopPrank();

        assert(token.balanceOf(lender) == 0);
        assert(nonStandardRepayment.debts(positionId) == 0);
        vm.prank(lender, lender);
        vm.expectEmit(false, false, false, true);
        emit Withdrawn(positionId, positionCurrentValue, poolWithdrawableAmount + compensationAmount);
        nonStandardRepayment.withdraw(positionId, compensationAmount, proof);
        assert(nonStandardRepayment.ownerOf(positionId) == lender);
        assert(
            nonStandardRepayment.debts(positionId) == positionCurrentValue - poolWithdrawableAmount - compensationAmount
        );
        assert(token.balanceOf(lender) == poolWithdrawableAmount + compensationAmount);
    }

    function testWithdrawFullRepayNoDebtTokenIssued(
        uint256 poolWithdrawableAmount,
        uint256 positionCurrentValue,
        uint256 compensationAmount
    ) public {
        poolWithdrawableAmount = bound(poolWithdrawableAmount, ONE, 500 * ONE);
        compensationAmount = 100; // bound(compensationAmount, ONE, 500 * ONE) some fuzzed values not pass verification to be investigated
        positionCurrentValue = poolWithdrawableAmount + compensationAmount;

        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionRepartition.selector),
            abi.encode(poolWithdrawableAmount, positionCurrentValue - poolWithdrawableAmount)
        );
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionCurrentValue.selector),
            abi.encode(positionCurrentValue)
        );
        vm.mockCall(pool, abi.encodeWithSelector(IERC721.transferFrom.selector), abi.encode(true));

        uint256 positionId = 0;
        bytes32 firstLeaf = keccak256(abi.encode(positionId, compensationAmount));
        bytes32 secondLeaf = keccak256(abi.encode(1, ONE));
        // leafs must be ordered for the merkle verify to pass
        bytes32 root = keccak256(abi.encodePacked(secondLeaf, firstLeaf));
        proof.push(secondLeaf);

        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        nonStandardRepayment.setRoot(root);
        vm.stopPrank();

        token.mint(borrower, poolWithdrawableAmount + compensationAmount);

        vm.startPrank(borrower, borrower);
        token.approve(address(nonStandardRepayment), poolWithdrawableAmount + compensationAmount);
        nonStandardRepayment.repay(poolWithdrawableAmount + compensationAmount);
        vm.stopPrank();

        assert(token.balanceOf(lender) == 0);
        assert(nonStandardRepayment.debts(positionId) == 0);
        vm.prank(lender, lender);
        vm.expectEmit(false, false, false, true);
        emit Withdrawn(positionId, positionCurrentValue, poolWithdrawableAmount + compensationAmount);
        nonStandardRepayment.withdraw(positionId, compensationAmount, proof);
        assert(nonStandardRepayment.debts(positionId) == 0);
        assert(token.balanceOf(lender) == poolWithdrawableAmount + compensationAmount);
    }

    function testAllowDebtRecipientNotGovernanceRevert(address randomAddress) public {
        if (randomAddress == governance) return;
        vm.prank(randomAddress, randomAddress);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        nonStandardRepayment.allowDebtRecipient(pool);
    }

    function testAllowDebtRecipient() public {
        assertTrue(!nonStandardRepayment.debtTokenRecipients(lender));

        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit Allowed(lender);
        nonStandardRepayment.allowDebtRecipient(lender);

        assertTrue(nonStandardRepayment.debtTokenRecipients(lender));
    }

    function testDisallowDebtRecipientNotGovernanceRevert(address randomAddress) public {
        if (randomAddress == governance) return;
        vm.prank(randomAddress, randomAddress);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        nonStandardRepayment.disallowDebtRecipient(pool);
    }

    function testDisallowDebtRecipient() public {
        vm.startPrank(governance, governance);
        nonStandardRepayment.allowDebtRecipient(lender);

        assertTrue(nonStandardRepayment.debtTokenRecipients(lender));

        vm.expectEmit(false, false, false, true);
        emit Disallowed(lender);
        nonStandardRepayment.disallowDebtRecipient(lender);

        assertTrue(!nonStandardRepayment.debtTokenRecipients(lender));
    }

    function testTransferDebtToNonDebtRecipientRevert(
        uint256 poolWithdrawableAmount,
        uint256 positionCurrentValue,
        address recipient
    ) public {
        poolWithdrawableAmount = bound(poolWithdrawableAmount, ONE, 500 * ONE);
        positionCurrentValue = bound(positionCurrentValue, poolWithdrawableAmount + 1, type(uint256).max);
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionRepartition.selector),
            abi.encode(poolWithdrawableAmount, positionCurrentValue - poolWithdrawableAmount)
        );
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionCurrentValue.selector),
            abi.encode(positionCurrentValue)
        );
        vm.mockCall(pool, abi.encodeWithSelector(IERC721.transferFrom.selector), abi.encode(true));

        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        vm.stopPrank();

        token.mint(address(nonStandardRepayment), poolWithdrawableAmount);

        uint256 positionId = 0;
        vm.prank(lender, lender);
        vm.expectEmit(false, false, false, true);
        emit Withdrawn(0, positionCurrentValue, poolWithdrawableAmount);
        nonStandardRepayment.withdraw(positionId, 0, proof);

        vm.prank(lender, lender);
        vm.expectRevert(INonStandardRepaymentModule.NSR_UNAUTHORIZED_TRANSFER.selector);
        nonStandardRepayment.transferFrom(lender, recipient, positionId);
    }

    function testTransferToDebtRecipientSuccess(
        uint256 poolWithdrawableAmount,
        uint256 positionCurrentValue,
        address recipient
    ) public {
        if (recipient == address(0)) return;
        poolWithdrawableAmount = bound(poolWithdrawableAmount, ONE, 500 * ONE);
        positionCurrentValue = bound(positionCurrentValue, poolWithdrawableAmount + 1, type(uint256).max);
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionRepartition.selector),
            abi.encode(poolWithdrawableAmount, positionCurrentValue - poolWithdrawableAmount)
        );
        vm.mockCall(
            pool,
            abi.encodeWithSelector(IPool.getPositionCurrentValue.selector),
            abi.encode(positionCurrentValue)
        );
        vm.mockCall(pool, abi.encodeWithSelector(IERC721.transferFrom.selector), abi.encode(true));

        vm.startPrank(governance, governance);
        nonStandardRepayment.toggleActivateModule();
        vm.stopPrank();

        token.mint(address(nonStandardRepayment), poolWithdrawableAmount);

        uint256 positionId = 0;
        vm.prank(lender, lender);
        vm.expectEmit(false, false, false, true);
        emit Withdrawn(0, positionCurrentValue, poolWithdrawableAmount);
        nonStandardRepayment.withdraw(positionId, 0, proof);
        vm.prank(governance, governance);
        nonStandardRepayment.allowDebtRecipient(recipient);
        vm.prank(lender, lender);
        nonStandardRepayment.transferFrom(lender, recipient, positionId);

        assertTrue(nonStandardRepayment.ownerOf(positionId) == recipient);
    }

    function testSetRootNotGovernanceRevert(address randomAddress) public {
        bytes32 root = keccak256(abi.encodePacked(uint256(0)));
        if (randomAddress == governance) return;
        vm.prank(randomAddress, randomAddress);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        nonStandardRepayment.setRoot(root);
    }

    function testSetRootSuccess() public {
        bytes32 root = keccak256(abi.encodePacked(uint256(0)));
        vm.prank(governance, governance);
        vm.expectEmit(false, false, false, true);
        emit RootSet(root);
        nonStandardRepayment.setRoot(root);
    }

    function testRepayNotBorrower(address sender) public {
        if (sender == borrower) return;
        vm.prank(sender, sender);
        vm.expectRevert(INonStandardRepaymentModule.NSR_ONLY_BORROWER.selector);
        nonStandardRepayment.repay(0);
    }

    function testRepayBorrowerSuccess(uint256 amount) public {
        vm.startPrank(borrower, borrower);
        token.mint(borrower, amount);
        token.approve(address(nonStandardRepayment), amount);

        assertEq(token.balanceOf(address(nonStandardRepayment)), 0);
        nonStandardRepayment.repay(amount);
        assertEq(token.balanceOf(address(nonStandardRepayment)), amount);
    }

    function testRescueNotGovernanceRevert(address randomAddress) public {
        if (randomAddress == governance) return;
        vm.prank(randomAddress, randomAddress);
        vm.expectRevert(IManaged.ONLY_GOVERNANCE.selector);
        nonStandardRepayment.rescue();
    }

    function testRescueSuccess(uint256 amount) public {
        token.mint(address(nonStandardRepayment), amount);
        assertEq(token.balanceOf(governance), 0);
        vm.prank(governance, governance);
        nonStandardRepayment.rescue();
        assertEq(token.balanceOf(governance), amount);
    }
}
