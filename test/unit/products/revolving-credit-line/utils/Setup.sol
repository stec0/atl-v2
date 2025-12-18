// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './RCLAssertions.sol';
import './Helpers.sol';
import '../../../../utils/Setup.sol';
import '../../../mocks/FreeERC20.sol';
import 'test/utils/EnvGetter.sol';

contract RevolvingCreditLineDeployment is RevolvingCreditLineFixture, RCLAssertions, Helpers, EnvGetter {
    using SafeERC20 for ERC20;
    using stdStorage for StdStorage;

    using FixedPointMathLib for uint256;

    uint256 HUNDRED_BILLION;
    uint256 constant SECONDS_PER_YEAR = 365 days;
    FreeERC20 token;
    FreeERC20 otherToken;
    uint256 toleratedImprecision;
    uint256 ONE;
    uint256 constant WAD = 1e18;
    uint256 constant RAY = 1e27;
    uint256 _1p;
    uint256 _2p;
    uint256 _5p;
    uint256 _6p;
    uint256 _7p;
    uint256 _8p;
    uint256 _9p;
    uint256 _10p;
    uint256 _11p;
    uint256 _12p;
    uint256 _13p;
    uint256 _14p;
    uint256 _15p;
    uint256 _16p;
    uint256 _17p;
    uint256 _18p;
    uint256 _19p;
    uint256 _20p;
    uint256 minDepositAmount;
    bytes32 BORROWER_ROLE;
    bytes32 REPAYER_ROLE;
    bytes32 LENDER_ROLE;
    bytes32 LENDER_ALLOWER_ROLE;

    RevolvingCreditLine revolvingCreditLineInstance;
    RevolvingCreditLine otherRevolvingCreditLineInstance;
    RevolvingCreditLine otherTokenRevolvingCreditLineInstance;

    uint256 maxBorrowableAmount;
    uint256 repaymentPeriod;
    uint256 loanDuration;

    uint256 minRate;
    uint256 maxRate;
    uint256 rateSpacing;
    uint256 lateRepaymentFeeRate;

    uint256 withdrawalFeesRate;
    uint256 exitFeesInflectionThreshold;
    uint256 exitFeesMinRate;
    uint256 exitFeesInflectionRate;
    uint256 exitFeesMaxRate;
    uint256 borrowingFeesRate;
    uint256 interestFeesRate;

    address custodian;

    string uniquePoolIdentifier;
    string otherPoolIdentifier;

    function setUp() public virtual override {
        super.setUp();
        token = new FreeERC20();
        otherToken = new FreeERC20();

        vm.prank(governance, governance);
        bytes32 PRODUCT_FACTORY_ROLE = keccak256('PRODUCT_FACTORY_ROLE');
        rolesManager.grantRole(PRODUCT_FACTORY_ROLE, address(rclFactory));

        token.setDecimals(getTokenDecimals());
        vm.label(address(token), 'PoolToken Contract');
        ONE = 10 ** FreeERC20(token).decimals();
        FixedPointMathLib.setDenominator(ONE);

        HUNDRED_BILLION = 1e11 * ONE;
        toleratedImprecision = FreeERC20(token).decimals() > 10 ? 100 : 10;
        _1p = ONE / 100;
        _2p = (2 * ONE) / 100;
        _5p = (5 * ONE) / 100;
        _6p = (6 * ONE) / 100;
        _7p = (7 * ONE) / 100;
        _8p = (8 * ONE) / 100;
        _9p = (9 * ONE) / 100;
        _10p = (10 * ONE) / 100;
        _11p = (11 * ONE) / 100;
        _12p = (12 * ONE) / 100;
        _13p = (13 * ONE) / 100;
        _14p = (14 * ONE) / 100;
        _15p = (15 * ONE) / 100;
        _16p = (16 * ONE) / 100;
        _17p = (17 * ONE) / 100;
        _18p = (18 * ONE) / 100;
        _19p = (19 * ONE) / 100;
        _20p = (20 * ONE) / 100;

        minDepositAmount = getMinDepositAmount(ONE);

        withdrawalFeesRate = getWithdrawalFeeRate(ONE);
        exitFeesInflectionThreshold = getExitFeesInflectionThreshold(ONE);
        exitFeesMinRate = getExitFeesMinRate(ONE);
        exitFeesInflectionRate = getExitFeesInflectionRate(ONE);
        exitFeesMaxRate = getExitFeesMaxRate(ONE);
        borrowingFeesRate = getBorrowingFeesRate(ONE);
        interestFeesRate = getInterestFeesRate(ONE);

        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        bytes memory custodianConfig = abi.encode(address(token));
        bytes memory otherTokenCustodianConfig = abi.encode(address(otherToken));

        maxBorrowableAmount = getMaxBorrowableAmount(ONE);

        repaymentPeriod = getRepaymentPeriod();
        loanDuration = getLoanDuration();
        lateRepaymentFeeRate = getLateRepaymentFeeRate(ONE);

        minRate = _5p;
        maxRate = _15p;
        rateSpacing = _1p;

        bytes memory parametersConfig = abi.encode(
            maxBorrowableAmount,
            minRate,
            maxRate,
            rateSpacing,
            repaymentPeriod,
            loanDuration,
            lateRepaymentFeeRate,
            minDepositAmount
        );

        uniquePoolIdentifier = 'BorrowerABC+RCL';

        vm.startPrank(governance);
        factoryRegistryProxy.deployProductInstance(
            RCL_ID,
            uniquePoolIdentifier,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            '',
            'BorrowerABC',
            'ABC'
        );
        revolvingCreditLineInstance = RevolvingCreditLine(factoryRegistryProxy.productInstances(uniquePoolIdentifier));

        otherPoolIdentifier = 'BorrowerDEF+RCL';
        factoryRegistryProxy.deployProductInstance(
            RCL_ID,
            otherPoolIdentifier,
            custodianConfig,
            feesControllerConfig,
            parametersConfig,
            '',
            'BorrowerABC',
            'DEF'
        );
        otherRevolvingCreditLineInstance = RevolvingCreditLine(
            factoryRegistryProxy.productInstances(otherPoolIdentifier)
        );

        string memory otherTokenPoolIdentifier = 'BorrowerGHI+RCL';
        factoryRegistryProxy.deployProductInstance(
            RCL_ID,
            otherTokenPoolIdentifier,
            otherTokenCustodianConfig,
            feesControllerConfig,
            parametersConfig,
            '',
            'BorrowerABC',
            'GHI'
        );
        otherTokenRevolvingCreditLineInstance = RevolvingCreditLine(
            factoryRegistryProxy.productInstances(otherTokenPoolIdentifier)
        );

        setRclAddress(address(revolvingCreditLineInstance));
        setTokenDecimals(FreeERC20(token).decimals());
        rolesManager = CentralRolesManager(address(revolvingCreditLineInstance.getRolesManager()));
        feesController = CentralFeesController(address(revolvingCreditLineInstance.FEES_CONTROLLER()));
        BORROWER_ROLE = rolesManager.BORROWER_ROLE();
        REPAYER_ROLE = rolesManager.REPAYER_ROLE();
        LENDER_ROLE = rolesManager.LENDER_ROLE();
        LENDER_ALLOWER_ROLE = rolesManager.LENDER_ALLOWER_ROLE();

        revolvingCreditLineInstance.toggleExitEnabled();
        otherRevolvingCreditLineInstance.toggleExitEnabled();
        rolesManager.togglePoolSpecificLender(uniquePoolIdentifier);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        vm.stopPrank();

        vm.label(address(revolvingCreditLineInstance), 'RevolvingCreditLineInstance');
        vm.label(address(rolesManager), 'RolesManager');
        vm.label(address(feesController), 'FeesController');

        custodian = address(revolvingCreditLineInstance.CUSTODIAN());

        token.mint(lenderOne, 10 * HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        token.approve(custodian, 10 * HUNDRED_BILLION);

        token.mint(lenderTwo, 10 * HUNDRED_BILLION);
        vm.prank(lenderTwo, lenderTwo);
        token.approve(custodian, 10 * HUNDRED_BILLION);
        token.mint(borrower, 10 * HUNDRED_BILLION);
        vm.prank(borrower, borrower);
        token.approve(address(revolvingCreditLineInstance), 10 * HUNDRED_BILLION);

        token.mint(address(this), 10 * HUNDRED_BILLION);
        token.approve(custodian, 10 * HUNDRED_BILLION);

        vm.startPrank(governance);
        // set pool associated addresses for role manager
        rolesManager.linkContractToPool(address(revolvingCreditLineInstance), uniquePoolIdentifier);
        rolesManager.linkContractToPool(address(feesController), uniquePoolIdentifier);
        rolesManager.linkContractToPool(address(custodian), uniquePoolIdentifier);
        vm.stopPrank();
    }

    function setPhase(DataTypes.PoolPhase phase) internal {
        bytes32 slotPoolPhase = bytes32(
            stdstore
                .target(address(revolvingCreditLineInstance))
                .sig(revolvingCreditLineInstance.poolPhase.selector)
                .find()
        );

        bytes32 mockedPoolPhase = bytes32(abi.encode(phase));
        vm.store(address(revolvingCreditLineInstance), slotPoolPhase, mockedPoolPhase);
    }

    function getToleratedImprecision() internal view virtual override returns (uint256) {
        return toleratedImprecision;
    }

    function getToken() internal view virtual override returns (address) {
        return address(token);
    }

    function getPool() internal view virtual override returns (address) {
        return address(revolvingCreditLineInstance);
    }

    function getExitFee(uint256 amount, uint256 timeUntilMaturity) internal view returns (uint256 fees) {
        uint256 loanAdvancement = (ONE * (loanDuration - timeUntilMaturity)) / loanDuration;
        uint256 actualRate = 0;
        if (loanAdvancement >= exitFeesInflectionThreshold) {
            actualRate =
                exitFeesInflectionRate +
                (exitFeesMaxRate - exitFeesInflectionRate).mul(loanAdvancement - exitFeesInflectionThreshold).div(
                    ONE - exitFeesInflectionThreshold
                );
        } else {
            actualRate =
                exitFeesMinRate +
                (exitFeesInflectionRate - exitFeesMinRate).mul(loanAdvancement).div(exitFeesInflectionThreshold);
        }
        fees = amount.mulUp(actualRate);
    }
}
