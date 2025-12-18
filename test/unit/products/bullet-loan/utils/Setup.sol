// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../loans/LoanSetUp.sol';

contract BulletDeployment is LoanSetup {
    Bullet bulletA;
    Bullet bulletB;
    BulletFactory bulletFactory;
    string instanceIdA;
    string instanceIdB;

    function setUp() public virtual override {
        super.setUp();

        LOAN_PRODUCT_ID = keccak256('BULLET');
        vm.startPrank(governance);
        bulletFactory = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(bulletFactory), 'BulletFactory Contract');
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(bulletFactory));

        factoryRegistryProxy.registerProductFactory(LOAN_PRODUCT_ID, bulletFactory);
        vm.stopPrank();

        paymentPeriod = 0;

        instanceIdA = 'IssuerAPool+Bullet';

        bulletA = Bullet(
            createPool({uniquePoolIdentifier: 'IssuerAPool+Bullet', name: 'IssuerAPool', symbol: 'A', pool: Pool.A})
        );

        // Labelling
        rolesManagerA = CentralRolesManager(address(bulletA.getRolesManager()));

        vm.startPrank(governance);
        rolesManagerA.togglePoolSpecificLender(instanceIdA);
        rolesManagerA.toggleRestrictionsForPool(instanceIdA);
        vm.stopPrank();
        address custodianA = address(bulletA.CUSTODIAN());
        vm.label(address(bulletA), 'BulletA');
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
        token.approve(address(bulletA), type(uint256).max);

        instanceIdB = 'IssuerBPool+BULLET';

        bulletB = Bullet(
            createPool({uniquePoolIdentifier: 'IssuerBPool+BULLET', name: 'IssuerBPool', symbol: 'B', pool: Pool.B})
        );

        // Labelling
        rolesManagerB = CentralRolesManager(address(bulletB.getRolesManager()));
        vm.startPrank(governance);
        rolesManagerB.togglePoolSpecificLender(instanceIdB);
        rolesManagerB.toggleRestrictionsForPool(instanceIdB);
        vm.stopPrank();
        address custodianB = address(bulletB.CUSTODIAN());
        vm.label(address(bulletB), 'BulletB');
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
        token.approve(address(bulletB), type(uint256).max);

        vm.startPrank(governance, governance);
        rolesManagerA.linkContractToPool(address(bulletA), instanceIdA);
        rolesManagerA.linkContractToPool(address(custodianA), instanceIdA);
        rolesManagerB.linkContractToPool(address(bulletB), instanceIdB);
        rolesManagerB.linkContractToPool(address(custodianB), instanceIdB);
        vm.stopPrank();
    }
}
