// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import '../../test-utils/UserActions.sol';
import '../../test-utils/External_State_Assertions.sol';
import '../../../utils/Setup.sol';
import '../../../../src/common/roles-manager/CentralRolesManager.sol';

contract InstallmentLoanDeployment is InstallmentLoanFixture, UserActions, External_State_Assertions {
    using SafeERC20 for ERC20;

    uint256 ONE;
    ERC20 token;
    address custodian;
    string instanceId;

    function setUp() public virtual override {
        super.setUp();
        token = ERC20(getTokenAddress());
        ONE = 10 ** token.decimals();
        vm.label(address(token), 'PoolToken Contract');
        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        CentralRolesManager(rolesManager).grantRole(PRODUCT_FACTORY_ROLE, address(installmentLoanFactory));
    }

    function createPool() internal returns (address poolAddress) {
        vm.startPrank(governance);
        bytes memory ratesAmountsConfig = abi.encode(
            (5 * ONE) / 100,
            (15 * ONE) / 100,
            ONE / 100,
            10 * ONE,
            0,
            0,
            ONE,
            0
        );
        bytes memory durationsConfig = abi.encode(10 weeks, 1 days, 1 hours, 1 hours, 1 weeks);

        bytes memory custodianConfig = abi.encode(address(token));

        bytes memory feesControllerConfig = abi.encode(0, 0, 0, 0, 0, 0, 0);

        factoryRegistryProxy.deployProductInstance(
            IL_ID,
            'BorrowerA+IL',
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'BorrowerA',
            'A'
        );

        instanceId = 'BorrowerA+IL';
        poolAddress = factoryRegistryProxy.productInstances('BorrowerA+IL');
        custodian = address(InstallmentLoan(poolAddress).CUSTODIAN());
        rolesManager = CentralRolesManager(address(InstallmentLoan(poolAddress).getRolesManager()));
        vm.label(custodian, 'Custodian');
        vm.stopPrank();
        vm.label(poolAddress, 'Installment Loan');

        vm.startPrank(governance, governance);
        CentralRolesManager(rolesManager).linkContractToPool(poolAddress, instanceId);
        CentralRolesManager(rolesManager).togglePoolSpecificLender(instanceId);
        CentralRolesManager(rolesManager).toggleRestrictionsForPool(instanceId);
        vm.stopPrank();
    }
}
