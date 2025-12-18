// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';

import 'src/common/custodian/IPoolCustodian.sol';

import '../../../utils/Setup.sol';
import '../../test-utils/External_State_Assertions.sol';
import '../../test-utils/Helpers.sol';
import '../../test-utils/UserActions.sol';

contract RevolvingCreditLineDeployment is RevolvingCreditLineFixture, Helpers, UserActions, External_State_Assertions {
    using SafeERC20 for ERC20;
    using stdStorage for StdStorage;

    uint256 ONE;
    ERC20 token;
    RevolvingCreditLine rcl;
    address public rclAddress;
    address custodian;
    uint256 loanDuration;
    uint256 repaymentPeriod;
    uint256 minDepositAmount;
    uint256 maxRate;
    uint256 minRate;
    uint256 rateSpacing;

    bytes32 poolId;

    function setUp() public virtual override {
        super.setUp();

        token = ERC20(getTokenAddress());
        ONE = 10 ** token.decimals();
        vm.label(address(token), 'PoolToken Contract');
        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        CentralRolesManager(rolesManager).grantRole(PRODUCT_FACTORY_ROLE, address(rclFactory));
        rclAddress = createPool();
        allowBorrowerAndRepayerForPool({
            governance: governance,
            borrower: borrower,
            rcl: address(rcl),
            poolId: 'BorrowerA+RCL'
        });
    }

    function createPool(
        bytes memory parametersConfig,
        bytes memory custodianConfig,
        bytes memory feesControllerConfig,
        string memory name,
        string memory symbol,
        bytes32 productId,
        string memory uniquePoolIdentifier
    ) internal returns (address poolAddress) {
        vm.startPrank(governance);
        factoryRegistryProxy.deployProductInstance(
            productId,
            uniquePoolIdentifier,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            name,
            symbol
        );
        poolAddress = factoryRegistryProxy.productInstances(uniquePoolIdentifier);
        rcl = RevolvingCreditLine(poolAddress);
        custodian = address(rcl.CUSTODIAN());
        vm.stopPrank();
        vm.label(custodian, 'Custodian');
        vm.label(poolAddress, 'rcl');

        vm.startPrank(governance, governance);
        CentralRolesManager(rolesManager).linkContractToPool(poolAddress, uniquePoolIdentifier);
        CentralRolesManager(rolesManager).togglePoolSpecificLender(uniquePoolIdentifier);
        CentralRolesManager(rolesManager).toggleRestrictionsForPool(uniquePoolIdentifier);
        vm.stopPrank();
    }

    function createPool(
        bytes memory _parametersConfig,
        bytes memory _feesControllerConfig,
        string memory uniqueID
    ) internal returns (address poolAddress) {
        uint256 maxBorrowableAmount = 3e10 * ONE;
        minRate = ONE / 10;
        maxRate = (3 * ONE) / 10;
        rateSpacing = ONE / 100;
        repaymentPeriod = 1 weeks;
        uint256 lateRepaymentFeeRate = 0;
        minDepositAmount = ONE;
        loanDuration = 10 weeks;
        bytes memory parametersConfig = keccak256(_parametersConfig) != keccak256('')
            ? _parametersConfig
            : abi.encode(
                maxBorrowableAmount,
                minRate,
                maxRate,
                rateSpacing,
                repaymentPeriod,
                loanDuration,
                lateRepaymentFeeRate,
                minDepositAmount
            );

        bytes memory custodianConfig = abi.encode(address(token));

        bytes memory feesControllerConfig = keccak256(_feesControllerConfig) != keccak256('')
            ? _feesControllerConfig
            : abi.encode(0, 0, 0, 0, 0, 0, 0);

        vm.startPrank(governance);
        factoryRegistryProxy.deployProductInstance(
            RCL_ID,
            uniqueID,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'BorrowerA',
            'A'
        );
        poolAddress = factoryRegistryProxy.productInstances(uniqueID);
        rcl = RevolvingCreditLine(poolAddress);
        custodian = address(rcl.CUSTODIAN());
        rolesManager = CentralRolesManager(address(rcl.getRolesManager()));
        rcl.toggleExitEnabled();
        vm.stopPrank();
        vm.label(custodian, 'Custodian');
        vm.label(poolAddress, 'rcl');

        vm.startPrank(governance, governance);
        CentralRolesManager(rolesManager).linkContractToPool(poolAddress, uniqueID);
        CentralRolesManager(rolesManager).togglePoolSpecificLender(uniqueID);
        CentralRolesManager(rolesManager).toggleRestrictionsForPool(uniqueID);
        vm.stopPrank();
    }

    function createPool() internal returns (address poolAddress) {
        return createPool('', '', 'BorrowerA+RCL');
    }

    ///@dev override to force a revert if failing assertion to improve dev ex (prevent searching the traces)
    function assertApproxEqAbs(uint256 a, uint256 b, uint256 maxDelta) internal virtual override {
        uint256 delta = stdMath.delta(a, b);

        if (delta > maxDelta) {
            emit log('Error: a ~= b not satisfied [uint]');
            emit log_named_uint('  Expected', b);
            emit log_named_uint('    Actual', a);
            emit log_named_uint(' Max Delta', maxDelta);
            emit log_named_uint('     Delta', delta);
            fail();
            revert();
        }
    }
}
