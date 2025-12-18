// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;
import '../../loans/LoanSetUp.sol';

contract InstallmentLoanDeployment is LoanSetup {
    InstallmentLoan installmentLoanA;
    InstallmentLoan installmentLoanB;
    InstallmentLoanFactory installmentLoanFactory;
    string instanceIdA;
    string instanceIdB;

    function setUp() public virtual override {
        super.setUp();

        LOAN_PRODUCT_ID = keccak256('IL');
        vm.startPrank(governance);
        installmentLoanFactory = new InstallmentLoanFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(installmentLoanFactory), 'InstallmentLoanFactory Contract');
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(installmentLoanFactory));
        factoryRegistryProxy.registerProductFactory(LOAN_PRODUCT_ID, installmentLoanFactory);
        vm.stopPrank();

        paymentPeriod = getPaymentPeriod();

        instanceIdA = 'IssuerAPool+InstallmentLoan';

        installmentLoanA = InstallmentLoan(
            createPool({
                uniquePoolIdentifier: 'IssuerAPool+InstallmentLoan',
                name: 'IssuerAPool',
                symbol: 'A',
                pool: Pool.A
            })
        );

        // Labelling
        rolesManagerA = CentralRolesManager(address(installmentLoanA.getRolesManager()));
        vm.startPrank(governance);
        rolesManagerA.togglePoolSpecificLender(instanceIdA);
        rolesManagerA.toggleRestrictionsForPool(instanceIdA);
        vm.stopPrank();
        address custodianA = address(installmentLoanA.CUSTODIAN());
        vm.label(address(installmentLoanA), 'installmentLoanA');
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
        token.approve(address(installmentLoanA), type(uint256).max);

        instanceIdB = 'IssuerBPool+InstallmentLoan';

        installmentLoanB = InstallmentLoan(
            createPool({
                uniquePoolIdentifier: 'IssuerBPool+InstallmentLoan',
                name: 'IssuerBPool',
                symbol: 'B',
                pool: Pool.B
            })
        );

        // Labelling
        rolesManagerB = CentralRolesManager(address(installmentLoanB.getRolesManager()));
        vm.startPrank(governance);
        rolesManagerB.togglePoolSpecificLender(instanceIdB);
        rolesManagerB.toggleRestrictionsForPool(instanceIdB);
        address custodianB = address(installmentLoanB.CUSTODIAN());
        vm.stopPrank();
        vm.label(address(installmentLoanB), 'installmentLoanB');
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
        token.approve(address(installmentLoanB), type(uint256).max);

        vm.startPrank(governance, governance);
        rolesManagerA.linkContractToPool(address(installmentLoanA), instanceIdA);
        rolesManagerA.linkContractToPool(address(custodianA), instanceIdA);
        rolesManagerB.linkContractToPool(address(installmentLoanB), instanceIdB);
        rolesManagerB.linkContractToPool(address(custodianB), instanceIdB);
        vm.stopPrank();
    }
}
