// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;
import '../../loans/LoanSetUp.sol';

contract CouponBulletDeployment is LoanSetup {
    CouponBullet couponBulletA;
    CouponBullet couponBulletB;
    CouponBulletFactory couponBulletFactory;
    string instanceIdA;
    string instanceIdB;

    function setUp() public virtual override {
        super.setUp();

        LOAN_PRODUCT_ID = keccak256('CB');
        vm.startPrank(governance);
        couponBulletFactory = new CouponBulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(couponBulletFactory), 'CouponBulletFactory Contract');
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(couponBulletFactory));
        factoryRegistryProxy.registerProductFactory(LOAN_PRODUCT_ID, couponBulletFactory);
        vm.stopPrank();

        instanceIdA = 'IssuerAPool+CouponBullet';

        paymentPeriod = getPaymentPeriod();
        couponBulletA = CouponBullet(
            createPool({
                uniquePoolIdentifier: 'IssuerAPool+CouponBullet',
                name: 'IssuerAPool',
                symbol: 'A',
                pool: Pool.A
            })
        );

        // Labelling
        rolesManagerA = CentralRolesManager(address(couponBulletA.getRolesManager()));
        vm.startPrank(governance);
        rolesManagerA.togglePoolSpecificLender(instanceIdA);
        rolesManagerA.toggleRestrictionsForPool(instanceIdA);
        vm.stopPrank();
        address custodianA = address(couponBulletA.CUSTODIAN());
        vm.label(address(couponBulletA), 'CouponBulletA');
        vm.label(address(rolesManagerA), 'RolesManagerA');
        vm.label(address(custodianA), 'CustodianA');
        BORROWER_ROLE = rolesManagerA.BORROWER_ROLE();
        // Token approvals
        vm.prank(lenderOne);
        token.approve(custodianA, type(uint256).max);
        vm.prank(lenderTwo);
        token.approve(custodianA, type(uint256).max);
        vm.prank(lenderThree);
        token.approve(custodianA, type(uint256).max);
        vm.prank(lenderFour);
        token.approve(custodianA, type(uint256).max);
        vm.prank(borrower);
        token.approve(custodianA, type(uint256).max);
        vm.prank(borrower);
        token.approve(address(couponBulletA), type(uint256).max);

        instanceIdB = 'IssuerBPool+CouponBullet';

        couponBulletB = CouponBullet(
            createPool({
                uniquePoolIdentifier: 'IssuerBPool+CouponBullet',
                name: 'IssuerBPool',
                symbol: 'B',
                pool: Pool.B
            })
        );

        // Labelling
        rolesManagerB = CentralRolesManager(address(couponBulletB.getRolesManager()));
        vm.startPrank(governance);
        rolesManagerB.togglePoolSpecificLender(instanceIdB);
        rolesManagerB.toggleRestrictionsForPool(instanceIdB);
        address custodianB = address(couponBulletB.CUSTODIAN());
        vm.stopPrank();
        vm.label(address(couponBulletB), 'CouponBulletB');
        vm.label(address(rolesManagerB), 'RolesManagerB');
        vm.label(address(custodianB), 'CustodianB');

        // Token approvals
        vm.prank(lenderOne);
        token.approve(custodianB, type(uint256).max);
        vm.prank(lenderTwo);
        token.approve(custodianB, type(uint256).max);
        vm.prank(lenderThree);
        token.approve(custodianB, type(uint256).max);
        vm.prank(lenderFour);
        token.approve(custodianB, type(uint256).max);
        vm.prank(borrower);
        token.approve(custodianB, type(uint256).max);
        vm.prank(borrower);
        token.approve(address(couponBulletB), type(uint256).max);

        vm.startPrank(governance, governance);
        rolesManagerA.linkContractToPool(address(couponBulletA), instanceIdA);
        rolesManagerA.linkContractToPool(address(custodianA), instanceIdA);
        rolesManagerB.linkContractToPool(address(couponBulletB), instanceIdB);
        rolesManagerB.linkContractToPool(address(custodianB), instanceIdB);
        vm.stopPrank();
    }
}
