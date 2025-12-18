// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';

import 'src/common/roles-manager/interfaces/IManaged.sol';
import 'src/common/roles-manager/CentralRolesManager.sol';
import 'src/products/RevolvingCreditLines/libraries/RCLValidation.sol';

import '../../../utils/Setup.sol';
import '../../mocks/FreeERC20.sol';

contract RCLFactoryTest is RevolvingCreditLineFixture {
    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'RCLFactoryTest Contract');
        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(rclFactory));
    }

    function testDeployRCLWrongRolesManagerRevert() public {
        address wrongAddress = address(1);
        vm.mockCall(wrongAddress, abi.encodeWithSelector(IERC165.supportsInterface.selector), abi.encode(false));
        FreeERC20 token = new FreeERC20();
        PoolCustodian custodian = new PoolCustodian(rolesManager, ERC20(address(token)));
        vm.expectRevert(IManaged.WRONG_INPUT.selector);
        new RevolvingCreditLine(
            wrongAddress,
            custodian,
            ICentralFeesController(address(1)),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testDeployFactoryZeroAddressRevert() public {
        vm.expectRevert(IProductFactory.ZERO_ADDRESS_NOT_ALLOWED.selector);
        new RCLFactory(address(0), address(0), address(0));
    }

    function testSenderDifferentThanRegistryNotAllowed() public {
        vm.prank(governance);
        vm.expectRevert(IProductFactory.UNAUTHORIZED.selector);
        rclFactory.deploy(
            governance,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidCustodianConfig() public {
        vm.prank(address(factoryRegistryProxy), address(factoryRegistryProxy));

        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        rclFactory.deploy(
            governance,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidFeeConfig() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));

        vm.prank(address(factoryRegistryProxy), address(factoryRegistryProxy));

        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidParametersConfig() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        vm.prank(address(factoryRegistryProxy), address(factoryRegistryProxy));

        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidRateBoundaries() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        bytes memory parametersConfig = abi.encode(
            10 ether,
            0.05 ether,
            0.05 ether,
            0.01 ether,
            1 weeks,
            0,
            0,
            1 ether
        );

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(RCLValidation.INVALID_RATE_BOUNDARIES.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidRateBoundariesV2() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        bytes memory parametersConfig = abi.encode(
            10 ether,
            0.05 ether,
            0.04 ether,
            0.01 ether,
            1 weeks,
            0,
            0,
            1 ether
        );

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(RCLValidation.INVALID_RATE_BOUNDARIES.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidZeroRateSpacing() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        bytes memory parametersConfig = abi.encode(10 ether, 0.05 ether, 0.15 ether, 0 ether, 1 weeks, 0, 0, 1 ether);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(RCLValidation.INVALID_ZERO_RATE_SPACING.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidRateSpacing() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        bytes memory parametersConfig = abi.encode(
            10 ether,
            0.05 ether,
            0.15 ether,
            0.03 ether,
            1 weeks,
            0,
            0,
            1 ether
        );

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(RCLValidation.INVALID_RATE_PARAMETERS.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidMinDepositAmount() public {
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        bytes memory parametersConfig = abi.encode(
            10 ether,
            0.05 ether,
            0.15 ether,
            0.05 ether,
            1 weeks,
            1 ether,
            1 ether,
            0
        );

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(RCLValidation.INVALID_ZERO_MIN_DEPOSIT_AMOUNT.selector);
        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );
    }

    function testSuccessfullDeployment() public {
        vm.startPrank(address(factoryRegistryProxy));
        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory parametersConfig = abi.encode(
            10 ether,
            0.05 ether,
            0.15 ether,
            0.01 ether,
            1 weeks,
            1 weeks,
            0.02 ether,
            1 ether
        );

        address predictedDeployedAddress = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xd6),
                            bytes1(0x94),
                            address(rclFactory),
                            bytes1(uint8(vm.getNonce(address(rclFactory)) + 1))
                        )
                    )
                )
            )
        );

        rclFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            parametersConfig,
            'name',
            'symbol'
        );

        IRolesManager _rolesManager = RevolvingCreditLine(predictedDeployedAddress).getRolesManager();
        assertTrue(_rolesManager.isGovernance(governance));
        // TODO put back
        // assertTrue(CentralRolesManager(address(_rolesManager)).lenderRestrictionsEnabled());
    }
}
