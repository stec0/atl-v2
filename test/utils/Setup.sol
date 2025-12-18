// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';

import 'src/FactoryRegistry.sol';
import './UUPS_Proxy.sol';
import 'src/products/Loans/BulletLoan/factory/BulletFactory.sol';
import 'src/products/Loans/CouponBulletLoan/factory/CouponBulletFactory.sol';
import 'src/products/Loans/InstallmentLoan/factory/InstallmentLoanFactory.sol';
import 'src/products/RevolvingCreditLines/RCLFactory.sol';

contract FactoryRegistryFixture is Test {
    event ProductFactoryRegistered(bytes32 indexed productId, address factory);
    event ProductFactoryUnregistered(bytes32 indexed productId);
    event ProductInstanceDeployed(
        bytes32 indexed productId,
        address indexed governance,
        string instanceId,
        address instance,
        bytes custodianConfig,
        bytes feesControllerConfig,
        bytes parametersConfigFirstPart,
        bytes parametersConfigSecondPart,
        string name,
        string symbol
    );

    FactoryRegistry factoryRegistryProxy;

    address constant governance = address(uint160(uint256(keccak256('GOVERNANCE'))));
    address constant lenderOne = address(uint160(uint256(keccak256('LENDER_ONE'))));
    address constant lenderTwo = address(uint160(uint256(keccak256('LENDER_TWO'))));
    address constant lenderThree = address(uint160(uint256(keccak256('LENDER_THREE'))));
    address constant lenderFour = address(uint160(uint256(keccak256('LENDER_FOUR'))));
    address constant lenderFive = address(uint160(uint256(keccak256('LENDER_FIVE'))));
    address constant lenderSix = address(uint160(uint256(keccak256('LENDER_SIX'))));
    address constant lenderSeven = address(uint160(uint256(keccak256('LENDER_SEVEN'))));
    address constant lenderEight = address(uint160(uint256(keccak256('LENDER_EIGHT'))));
    address constant borrower = address(uint160(uint256(keccak256('BORROWER'))));

    // Deploys the FactoryRegistry needed by all products
    function setUp() public virtual {
        vm.label(governance, 'Governance');
        vm.prank(governance, governance);
        FactoryRegistry factoryRegistry = new FactoryRegistry();
        UUPSProxy proxy = new UUPSProxy(address(factoryRegistry), '');
        factoryRegistryProxy = FactoryRegistry(address(proxy));
        require(factoryRegistryProxy.version() == 0);
        factoryRegistryProxy.initialize(governance);
        require(factoryRegistryProxy.version() == 1);
        require(factoryRegistryProxy.owner() == governance);
        vm.label(address(factoryRegistry), 'FactoryRegistry Contract');
        vm.label(address(factoryRegistryProxy), 'FactoryRegistryProxy Contract');
        vm.label(lenderOne, 'Lender One');
        vm.label(lenderTwo, 'Lender Two');
        vm.label(lenderThree, 'Lender Three');
        vm.label(lenderFour, 'Lender Four');
        vm.label(lenderFive, 'Lender Five');
        vm.label(lenderSix, 'Lender Six');
        vm.label(lenderSeven, 'Lender Seven');
        vm.label(lenderEight, 'Lender Eight');
        vm.label(borrower, 'Borrower');
    }
}

contract CommonEvents {
    event Transfer(address indexed from, address indexed to, uint256 indexed tokenId);
    event RolesManagerUpdated(address indexed rolesManager);
    event OptOutToggled(bool isOptOutActivated);
    event DetachToggled(bool isDetachActivated);
    event FreezePeriodSet(uint256 freezePeriod);
    event NonStandardRepaymentProcedureStarted(address nonStandardRepaymentModule, uint256 delay);
    event TimelockExecuted(uint256 amount);
    event TimelockCancelled();
    event FeesControllerSet(address feesController);
    event PositionDescriptorSet(address positionDescriptor);
    event RescueProcedureStarted(address recipient, uint256 delay);
    event NonStandardProcedureStarted(address recipient, uint256 delay);
}

contract LoanEvents is CommonEvents {
    event Deposited(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 amount);
    event RateUpdated(uint256 indexed positionId, address indexed owner, uint256 oldRate, uint256 newRate);
    event PartiallyWithdrawn(uint256 indexed positionId, address indexed owner, uint256 amount);
    event Withdrawn(uint256 indexed positionId, address indexed owner, uint256 amount);
    event TickBorrowed(
        uint256 rate,
        uint256 borrowedAmount,
        uint256 remainingAmountToBorrow,
        uint256 singleCouponPaymentAmount,
        uint256 repaymentEarningsPart
    );
    event Borrowed(
        address indexed borrower,
        uint256 borrowedAmount,
        uint256 borrowingFee,
        uint256 cancellationFeeEscrow
    );
    event BookBuildingPhaseEnabled(address contractAddress, uint256 cancellationFeeEscrow);
    event EscrowWithdrawn(uint256 amount);
    event OriginationPhaseEnabled(address contractAddress);
    event LoanOriginationCancelled(address contractAddress, uint256 remainingEscrow);
    event CancelFeeDistributedInTick(uint256 rate, uint256 cancellationFee);
    event TickRepaid(uint256 rate, uint256 repaidAmount, uint256 fees);
    event PrincipalRepaid(address indexed borrower, uint256 repaidAmount, uint256 fees);
    event PaymentMade(address indexed borrower, uint256 numberCoupon, uint256 paidAmount, uint256 fees);
    event EscrowWithdrawn(address indexed contractAddress, uint256 amount);
    event MinDepositAmountUpdated(uint256 minDepositAmount);
    event EarlyRepayEnabled(bool earlyRepayEnabled);
}

contract LoanFixture is FactoryRegistryFixture, LoanEvents {
    CentralRolesManager rolesManager;
    CentralFeesController feesController;

    function setUp() public virtual override {
        super.setUp();
        vm.startPrank(governance);
        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
        vm.stopPrank();
    }
}

contract CouponBulletFixture is FactoryRegistryFixture, LoanEvents {
    CentralRolesManager rolesManager;
    CentralFeesController feesController;
    CouponBulletFactory couponBulletFactory;
    bytes32 constant CB_ID = keccak256('CB');

    function setUp() public virtual override {
        super.setUp();
        vm.startPrank(governance);
        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
        couponBulletFactory = new CouponBulletFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(couponBulletFactory), 'CouponBulletFactory Contract');
        factoryRegistryProxy.registerProductFactory(CB_ID, couponBulletFactory);
        vm.stopPrank();
    }
}

contract InstallmentLoanFixture is FactoryRegistryFixture, LoanEvents {
    CentralRolesManager rolesManager;
    CentralFeesController feesController;
    InstallmentLoanFactory installmentLoanFactory;
    bytes32 constant IL_ID = keccak256('IL');

    function setUp() public virtual override {
        super.setUp();
        vm.startPrank(governance);
        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
        installmentLoanFactory = new InstallmentLoanFactory(
            address(factoryRegistryProxy),
            address(rolesManager),
            address(feesController)
        );
        vm.label(address(installmentLoanFactory), 'InstallmentLoanFactory Contract');
        factoryRegistryProxy.registerProductFactory(IL_ID, installmentLoanFactory);
        vm.stopPrank();
    }
}

contract RevolvingCreditLineFixture is FactoryRegistryFixture, CommonEvents {
    event RateUpdated(uint256 indexed positionId, uint256 newRate, uint256 movedAmount);
    event TickBorrowed(uint256 rate, uint256 borrowedAmount);
    event Borrowed(uint256 borrowedAmount, uint256 fees, address to);
    event TickRepaid(uint256 rate, uint256 availableAmount);
    event Repaid(uint256 repaidAmount, uint256 fees);
    event Deposited(uint256 indexed positionId, address to, uint256 amount, uint256 rate, uint256 epochId);
    event Withdrawn(
        uint256 indexed positionId,
        uint256 amountToWithdraw,
        uint256 receivedAmount,
        uint256 withdrawalFees
    );
    event Closed();
    event Opened();
    event Detached(uint256 indexed positionId, uint256 receivedAmount, uint256 withdrawalFees);
    event OptedOut(uint256 indexed positionId, uint256 loanId);
    event Exited(
        uint256 indexed positionId,
        bool isFullyExited,
        uint256 unborrowedAmount,
        uint256 borrowedAmountToExit,
        uint256 receivedAmount,
        uint256 exitFees
    );
    event ExitedAmountRedistributedInTick(uint256 indexed rate, uint256 borrowedAmount);
    event FeesWithdrawn(uint256 fees);
    event MaxBorrowableAmountSet(uint256 amount);
    event MinDepositAmountSet(uint256 minDepositAmount);
    event RolloverEnabled(bool rolloverEnabled);
    event EarlyRepayEnabled(bool earlyRepayEnabled);
    event ExitEnabled(bool exitEnabled);

    CentralRolesManager rolesManager;
    CentralFeesController feesController;
    RCLFactory rclFactory;
    bytes32 constant RCL_ID = keccak256('RCL');

    function setUp() public virtual override {
        super.setUp();
        vm.startPrank(governance);
        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
        rclFactory = new RCLFactory(address(factoryRegistryProxy), address(rolesManager), address(feesController));
        vm.label(address(rclFactory), 'RCLFactory Contract');
        factoryRegistryProxy.registerProductFactory(RCL_ID, rclFactory);
        vm.stopPrank();
    }
}
