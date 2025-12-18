// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/utils/Strings.sol';

import 'src/FactoryRegistry.sol';
import 'src/libraries/FixedPointMathLib.sol';
import 'src/common/custodian/PoolCustodian.sol';
import 'src/common/roles-manager/CentralRolesManager.sol';
import 'src/products/Loans/BulletLoan/factory/BulletFactory.sol';
import 'src/common/fees/CentralFeesController.sol';

import './../../../utils/UUPS_Proxy.sol';
import '../../test-utils/Helpers.sol';

/**
 * @dev State setup for the functional tests for the Bullet product
 */
abstract contract StateSetup is DSTest, Helpers {
    using stdStorage for StdStorage;
    using FixedPointMathLib for uint256;

    bytes32 poolId;
    address bulletAddress;

    /**
     * Borrower persona structure
     */
    struct TestBorrower {
        // Address
        address account;
        // Initial token balance in token precision
        uint256 initialBalance;
    }

    /**
     * Lender persona structure
     * The various quantities can be used in tests in order to progamatically take action for the lender
     * One can check the default scenarios below as an example
     */
    struct TestLender {
        // Index in the array - equal to the position ID for now
        uint256 index;
        // Address
        address account;
        // Rate of the position
        uint256 rate;
        // Amount to deposit in the Book Building phase in token precision
        uint256 amountToDeposit;
        // Amount to withdraw in the Book Building phase in token precision
        uint256 amountToWithdraw_BuildingPhase;
        // True if the non borrowed funds should be withdrawn in the issued phase
        bool shouldWithdrawNonborrowedFunds;
        // Lender initial balance
        uint256 initialBalance;
    }

    /**
     * Tick test storage filled during setup
     */
    struct TestTick {
        uint256 depositedAmount;
        uint256 borrowedAmount;
        uint256 cancellationFee;
    }

    /**
     * Misc storage filled during setup
     */
    struct ExpectedTestInstanceMetadata {
        uint256 totalDepositedAmount;
        uint256 escrowedAmount;
        uint256 borrowedAmount;
        uint256 borrowingFee;
    }

    FactoryRegistry factoryRegistryProxy;

    ERC20 token;
    uint256 ONE;
    PoolCustodian custodian;
    CentralRolesManager rolesManager;
    CentralFeesController feesController;

    bytes32 constant SBI_ID = keccak256('BULLET');
    bytes32 constant BORROWER_ROLE = keccak256('BORROWER_ROLE');
    string constant instanceId = 'SBIFunctionalTest';

    Bullet bullet;

    BulletFactory bulletFactory;

    address constant governance = address(uint160(uint256(keccak256('GOVERNANCE'))));
    TestBorrower borrower;
    TestLender[] lenders;

    mapping(uint256 => TestTick) testTicks;
    ExpectedTestInstanceMetadata expectedTestInstanceMetadata;

    /**
     * @dev Setup method
     * Deploys the factory registry proxy and initializes it with implementation
     * The SBI factory is registered to the factory registry
     * A new SBI instance is created according to the defined pool parameters
     * The test storage is derived according to the defined pool parameters, borrower and lenders
     */
    function setUp() public virtual {
        vm.label(deployer, 'Deployer');
        vm.label(governance, 'Governance');

        vm.startPrank(deployer);
        token = ERC20(getTokenAddress());
        ONE = 10 ** token.decimals();
        vm.label(address(token), 'Token contract');

        FactoryRegistry factoryRegistry = new FactoryRegistry();
        vm.label(address(factoryRegistry), 'FactoryRegistry Contract');

        UUPSProxy proxy = new UUPSProxy(address(factoryRegistry), '');

        factoryRegistryProxy = FactoryRegistry(address(proxy));
        vm.label(address(factoryRegistryProxy), 'FactoryRegistryProxy Contract');

        require(factoryRegistryProxy.version() == 0);
        factoryRegistryProxy.initialize(governance);

        require(factoryRegistryProxy.version() == 1);
        require(factoryRegistryProxy.owner() == governance);

        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
        bulletFactory = new BulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(bulletFactory), 'BulletFactory Contract');
        vm.stopPrank();

        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        CentralRolesManager(rolesManager).grantRole(PRODUCT_FACTORY_ROLE, address(bulletFactory));

        vm.prank(governance);
        factoryRegistryProxy.registerProductFactory(SBI_ID, bulletFactory);

        (
            bytes memory ratesAmountsConfig,
            bytes memory durationsConfig,
            bytes memory feesControllerConfig,
            TestLender[] memory testLenders,
            TestBorrower memory testBorrower
        ) = defineTestParameters();

        bytes memory custodianConfig = abi.encode(token);
        vm.prank(governance);
        factoryRegistryProxy.deployProductInstance(
            SBI_ID,
            instanceId,
            custodianConfig,
            feesControllerConfig,
            ratesAmountsConfig,
            durationsConfig,
            'Test Name',
            'TS'
        );

        bulletAddress = factoryRegistryProxy.productInstances(instanceId);
        vm.label(bulletAddress, 'Bullet Contract');

        bullet = Bullet(bulletAddress);
        custodian = PoolCustodian(address(bullet.CUSTODIAN()));
        rolesManager = CentralRolesManager(address(bullet.getRolesManager()));
        feesController = CentralFeesController(address(bullet.FEES_CONTROLLER()));

        vm.startPrank(governance, governance);
        rolesManager.linkContractToPool(bulletAddress, instanceId);
        rolesManager.togglePoolSpecificLender(instanceId);
        rolesManager.toggleRestrictionsForPool(instanceId);
        vm.stopPrank();

        borrower = testBorrower;
        for (uint256 i = 0; i < testLenders.length; i++) {
            lenders.push(testLenders[i]);
        }

        deriveTestInstanceState();
    }

    /**
     * @dev Define the parameters for the test
     * This method must be implemented by each test
     * If standard parameters are needed, one can use the `defineTestParameters_default` method
     * The expected quantities are
     *  - the parameters configurations for the pool,
     *  - the fee configurations for the pool,
     *  - the borrower object, see the associated struct for more details,
     *  - the list of lender object, see the associated struct for more details.
     */
    function defineTestParameters()
        internal
        view
        virtual
        returns (bytes memory, bytes memory, bytes memory, TestLender[] memory, TestBorrower memory);

    /**
     * @dev Derive the test storage based on the parameters previously defined, i.e. pool parameters, lenders and borrowers.
     * The accounts are fund with the proper balances.
     * The accounts are labeled.
     */
    function deriveTestInstanceState() internal {
        fundAccount(token, borrower.account, borrower.initialBalance);
        vm.label(borrower.account, 'Borrower');

        uint256 totalDepositedAmount = 0;
        for (uint160 i = 0; i < lenders.length; i++) {
            TestLender memory lender = lenders[i];

            fundAccount(token, lender.account, lender.amountToDeposit);
            vm.label(lender.account, string.concat('Lender ', Strings.toString(i)));

            testTicks[lender.rate].depositedAmount += lender.amountToDeposit - lender.amountToWithdraw_BuildingPhase;
            totalDepositedAmount += lender.amountToDeposit - lender.amountToWithdraw_BuildingPhase;
        }

        expectedTestInstanceMetadata.totalDepositedAmount = totalDepositedAmount;
        expectedTestInstanceMetadata.escrowedAmount = bullet.CANCELLATION_FEE_PC().mul(
            bullet.TARGET_ORIGINATION_AMOUNT(),
            ONE
        );

        if (totalDepositedAmount < bullet.TARGET_ORIGINATION_AMOUNT()) {
            expectedTestInstanceMetadata.borrowedAmount = totalDepositedAmount;
            for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
                testTicks[rate].borrowedAmount = testTicks[rate].depositedAmount;
            }
        } else {
            expectedTestInstanceMetadata.borrowedAmount = bullet.TARGET_ORIGINATION_AMOUNT();
            uint256 remainingAmountToBorrow = bullet.TARGET_ORIGINATION_AMOUNT();
            for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
                if (testTicks[rate].depositedAmount >= remainingAmountToBorrow) {
                    testTicks[rate].borrowedAmount = remainingAmountToBorrow;
                    break;
                }
                remainingAmountToBorrow -= testTicks[rate].depositedAmount;
                testTicks[rate].borrowedAmount = testTicks[rate].depositedAmount;
            }
        }

        if (bullet.CANCELLATION_FEE_PC().mul(totalDepositedAmount, ONE) < expectedTestInstanceMetadata.escrowedAmount) {
            for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
                testTicks[rate].cancellationFee = bullet.CANCELLATION_FEE_PC().mul(
                    testTicks[rate].depositedAmount,
                    ONE
                );
            }
        } else {
            uint256 remainingEscrowedAmount = expectedTestInstanceMetadata.escrowedAmount;
            for (uint256 rate = bullet.MIN_RATE(); rate <= bullet.MAX_RATE(); rate += bullet.RATE_SPACING()) {
                uint256 maxTickCancellationFee = bullet.CANCELLATION_FEE_PC().mul(testTicks[rate].depositedAmount, ONE);
                if (maxTickCancellationFee >= remainingEscrowedAmount) {
                    testTicks[rate].cancellationFee = remainingEscrowedAmount;
                    break;
                }
                testTicks[rate].cancellationFee = maxTickCancellationFee;
                remainingEscrowedAmount -= maxTickCancellationFee;
            }
        }

        expectedTestInstanceMetadata.borrowingFee = feesController.getBorrowingFeesRate(address(bullet)).mul(
            expectedTestInstanceMetadata.borrowedAmount,
            ONE
        );
    }
}
