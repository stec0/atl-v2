// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';

import 'src/interfaces/IProductFactory.sol';
import 'src/interfaces/IFactoryRegistry.sol';
import 'src/products/Loans/LoanBase/libraries/LoanValidation.sol';

import '../../../utils/Setup.sol';
import '../../mocks/FreeERC20.sol';

contract CouponBulletFactoryTest is LoanFixture {
    FreeERC20 token;
    CouponBulletFactory couponBulletFactory;
    bytes32 LOAN_PRODUCT_ID;

    function setUp() public override {
        super.setUp();
        LOAN_PRODUCT_ID = keccak256('CB');
        vm.startPrank(governance);
        couponBulletFactory = new CouponBulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(couponBulletFactory), 'BulletFactory Contract');
        factoryRegistryProxy.registerProductFactory(LOAN_PRODUCT_ID, couponBulletFactory);
        vm.stopPrank();
        vm.label(address(this), 'CouponBulletFactoryTest Contract');

        token = new FreeERC20();
        vm.label(address(token), 'Token');

        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(couponBulletFactory));
    }

    function testDeployFactoryZeroAddressRevert() public {
        vm.expectRevert(IProductFactory.ZERO_ADDRESS_NOT_ALLOWED.selector);
        new CouponBulletFactory(address(0), address(0), address(0));
    }

    function testSenderNotRegistry() public {
        vm.startPrank(governance);

        vm.expectRevert(IProductFactory.UNAUTHORIZED.selector);
        couponBulletFactory.deploy(
            governance,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidcustodianConfigNotAllowed() public {
        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        couponBulletFactory.deploy(
            governance,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidFeesConfigNotAllowed() public {
        bytes memory custodianConfig = abi.encode(address(token));

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            bytes('random'),
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidParametersConfigNotAllowed() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(IProductFactory.INVALID_PRODUCT_PARAMS.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            bytes('random'),
            bytes('random'),
            'name',
            'symbol'
        );
    }

    function testInvalidCouponPeriod() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 2 weeks);
        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.PAYMENT_PERIOD.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testIncompatibleCouponPeriodWithLoanDuration() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1.5 weeks, 0, 0, 0, 1 days);
        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.PAYMENT_PERIOD.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function tesCouponPeriodHigherThanLoanDuration() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 2 days);
        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.PAYMENT_PERIOD.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidRateBoundaries() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.05 ether, 0.01 ether, 0, 0, 1, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 24 hours);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_RATE_BOUNDARIES.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidRateBoundariesV2() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.04 ether, 0.01 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_RATE_BOUNDARIES.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidZeroRateSpacing() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_ZERO_RATE_SPACING.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidRateSpacing() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.03 ether, 0, 0, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_RATE_PARAMETERS.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidMinDepositAmount() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.05 ether, 0, 0, 0, 0, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 days);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_ZERO_MIN_DEPOSIT_AMOUNT.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidCancellationFeePercentage() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(
            0.05 ether,
            0.15 ether,
            0.01 ether,
            0,
            0.1 ether,
            1 ether,
            1 ether,
            0
        );
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 1 weeks);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_PERCENTAGE_VALUE.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testInvalidOriginationParameters() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(
            0.05 ether,
            0.15 ether,
            0.01 ether,
            1 ether,
            0.1 ether,
            1 ether,
            1 ether,
            2 ether
        );
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 0);

        vm.prank(address(factoryRegistryProxy));
        vm.expectRevert(LoanValidation.INVALID_ORIGINATION_PARAMETERS.selector);
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
    }

    function testSuccessfullDeployment() public {
        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory feesControllerConfig = abi.encode(0.05 ether, 0, 0, 0, 0, 0.1 ether, 0.15 ether);
        bytes memory ratesAmountsConfig = abi.encode(0.05 ether, 0.15 ether, 0.01 ether, 0, 1 weeks, 0, 1 ether, 0);
        bytes memory durationsConfig = abi.encode(1 weeks, 0, 0, 0, 7 days);

        address predictedDeployedAddress = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            bytes1(0xd6),
                            bytes1(0x94),
                            address(couponBulletFactory),
                            bytes1(uint8(vm.getNonce(address(couponBulletFactory)) + 1))
                        )
                    )
                )
            )
        );

        vm.prank(address(factoryRegistryProxy));
        couponBulletFactory.deploy(
            governance,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'name',
            'symbol'
        );
        IRolesManager _rolesManager = CouponBullet(predictedDeployedAddress).getRolesManager();
        assertTrue(_rolesManager.isGovernance(governance));
    }
}
