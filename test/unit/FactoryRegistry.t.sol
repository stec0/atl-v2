// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';

import 'src/interfaces/IProductFactory.sol';
import 'src/interfaces/IFactoryRegistry.sol';

import '../utils/Setup.sol';
import './mocks/FreeERC20.sol';

contract FactoryRegistryUnitTest is FactoryRegistryFixture {
    CentralRolesManager rolesManager;
    CentralFeesController feesController;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'FactoryRegistryUnitTest Contract');

        rolesManager = new CentralRolesManager(governance);

        feesController = new CentralFeesController(rolesManager);
    }

    // ############## Product Factory registration ##############

    function testSameProductRegistrationNotAllowed() public {
        vm.startPrank(governance);

        IProductFactory factoryOne = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(factoryOne));

        IProductFactory factoryTwo = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.expectRevert(IFactoryRegistry.PRODUCT_FACTORY_ALREADY_EXISTING.selector);
        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(factoryTwo));
    }

    function testSuccessfullRegistration() public {
        vm.startPrank(governance);

        IProductFactory factoryOne = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );

        vm.expectEmit(true, false, false, true);
        emit ProductFactoryRegistered('productOne', address(factoryOne));

        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(factoryOne));
        IProductFactory retrievedFactory = factoryRegistryProxy.productFactories('productOne');
        assertEq(address(retrievedFactory), address(factoryOne));
    }

    // ############## Product Factory unregistration ##############

    function testUnknownProductUnregistrationNotAllowed() public {
        vm.startPrank(governance);

        vm.expectRevert(IFactoryRegistry.PRODUCT_FACTORY_NOT_FOUND.selector);
        factoryRegistryProxy.unregisterProductFactory('productOne');
    }

    function testSuccessfullUnregistration() public {
        vm.startPrank(governance);

        IProductFactory factoryOne = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(factoryOne));

        vm.expectEmit(true, false, false, true);
        emit ProductFactoryUnregistered('productOne');

        factoryRegistryProxy.unregisterProductFactory('productOne');
        IProductFactory retrievedFactory = factoryRegistryProxy.productFactories('productOne');
        assertEq(address(retrievedFactory), address(0));
    }

    // ############## Deploy Product instance ##############

    function testDeployWithUnregisteredFactoryNotAllowed() public {
        vm.startPrank(governance);

        vm.expectRevert(IFactoryRegistry.PRODUCT_FACTORY_NOT_FOUND.selector);
        factoryRegistryProxy.deployProductInstance(
            'productOne',
            'instanceOne',
            bytes('random'),
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testDeployExistingInstanceNotAllowed() public {
        vm.startPrank(governance);

        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 1 ether, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        IProductFactory factoryOne = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(factoryOne));
        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(factoryOne));

        factoryRegistryProxy.deployProductInstance(
            'productOne',
            'instanceOne',
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );

        vm.expectRevert(IFactoryRegistry.PRODUCT_INSTANCE_ALREADY_EXISTING.selector);
        factoryRegistryProxy.deployProductInstance(
            'productOne',
            'instanceOne',
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name1',
            'symbol'
        );
    }

    function testSuccessfullDeployInstance() public {
        vm.startPrank(governance);

        FreeERC20 token = new FreeERC20();
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 1 ether, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        IProductFactory sbiFactory = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(sbiFactory));
        factoryRegistryProxy.registerProductFactory('productOne', IProductFactory(sbiFactory));

        address predictedDeployedAddress = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xd6),
                            bytes1(0x94),
                            address(sbiFactory),
                            bytes1(uint8(vm.getNonce(address(sbiFactory)) + 1))
                        )
                    )
                )
            )
        );

        vm.expectEmit(true, true, false, true);
        emit ProductInstanceDeployed(
            'productOne',
            governance,
            'instanceOne',
            predictedDeployedAddress,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
        factoryRegistryProxy.deployProductInstance(
            'productOne',
            'instanceOne',
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
        vm.stopPrank();

        address instance = factoryRegistryProxy.productInstances('instanceOne');
        assertEq(instance, predictedDeployedAddress);
    }
}
