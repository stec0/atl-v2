// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import './Helpers.sol';
import './LoanAssertions.sol';

contract LoanSetup is LoanFixture, LoanAssertions {
    uint256 _1p = 0.01 ether;
    uint256 _2p = 0.02 ether;
    uint256 _5p = 0.05 ether;
    uint256 _6p = 0.06 ether;
    uint256 _7p = 0.07 ether;
    uint256 _8p = 0.08 ether;
    uint256 _10p = 0.1 ether;
    uint256 _15p = 0.15 ether;
    uint256 SECONDS_PER_YEAR = 365 days;
    uint256 public ONE;
    bytes32 LOAN_PRODUCT_ID;
    CentralRolesManager rolesManagerA;
    CentralRolesManager rolesManagerB;

    FreeERC20 token;
    address custodianA;
    address custodianB;

    bytes32 BORROWER_ROLE;
    uint256 minDepositAmount;
    uint256 minOriginationAmount;
    uint256 targetOriginationAmount;
    uint256 HUNDRED_BILLION;

    uint256 cancellationFeePc;
    uint256 lateRepaymentFeeRate;

    uint256 minRate;
    uint256 maxRate;
    uint256 rateSpacing;
    uint256 paymentPeriod;

    bytes feesControllerConfig;
    bytes custodianConfig;

    struct PoolConfigs {
        uint256 repaymentPeriodDuration;
        uint256 bookBuildingPeriodDuration;
        uint256 lateRepaymentFeeRate;
        uint256 cancellationFeePc;
        uint256 loanOriginationDuration;
        uint256 loanDuration;
    }

    PoolConfigs poolAConfigs;
    PoolConfigs poolBConfigs;

    enum Pool {
        A,
        B
    }

    function setUp() public virtual override {
        super.setUp();

        token = new FreeERC20();

        ONE = 10 ** token.decimals();
        minDepositAmount = ONE;
        minOriginationAmount = 2 * ONE;
        targetOriginationAmount = 10 * ONE;
        HUNDRED_BILLION = 10e12 * ONE;
        FixedPointMathLib.setDenominator(ONE);
        minRate = _5p;
        maxRate = _15p;
        rateSpacing = _1p;

        // Distribute token balance
        token.mint(lenderOne, HUNDRED_BILLION);
        token.mint(lenderTwo, HUNDRED_BILLION);
        token.mint(lenderThree, HUNDRED_BILLION);
        token.mint(lenderFour, HUNDRED_BILLION);
        token.mint(borrower, HUNDRED_BILLION);

        feesControllerConfig = abi.encode(0, 0, 0, 0, 0, 0, 0);
        custodianConfig = abi.encode(address(token));

        minRate = _5p;
        maxRate = _15p;
        rateSpacing = _1p;

        poolAConfigs = PoolConfigs({
            repaymentPeriodDuration: getRepaymentDuration(),
            bookBuildingPeriodDuration: getBookBuildingDuration(),
            lateRepaymentFeeRate: 0,
            cancellationFeePc: 0,
            loanOriginationDuration: getLoanOriginationDuration(),
            loanDuration: getLoanDuration()
        });
        cancellationFeePc = _2p;
        lateRepaymentFeeRate = _10p;

        poolBConfigs = PoolConfigs({
            repaymentPeriodDuration: getRepaymentDuration(),
            bookBuildingPeriodDuration: getBookBuildingDuration(),
            lateRepaymentFeeRate: _10p,
            cancellationFeePc: _2p,
            loanOriginationDuration: getLoanOriginationDuration(),
            loanDuration: getLoanDuration()
        });

        rolesManager = new CentralRolesManager(governance);
        feesController = new CentralFeesController(rolesManager);
    }

    function createPool(
        string memory uniquePoolIdentifier,
        string memory name,
        string memory symbol,
        Pool pool
    ) internal returns (address poolAddress) {
        vm.startPrank(governance);

        bytes memory poolDurations;
        bytes memory poolAmountsAndRates;

        if (pool == Pool.A) {
            poolAmountsAndRates = abi.encode(
                minRate,
                maxRate,
                rateSpacing,
                targetOriginationAmount,
                poolAConfigs.lateRepaymentFeeRate,
                poolAConfigs.cancellationFeePc,
                minDepositAmount,
                minOriginationAmount
            );

            poolDurations = abi.encode(
                poolAConfigs.loanDuration,
                poolAConfigs.repaymentPeriodDuration,
                poolAConfigs.loanOriginationDuration,
                poolAConfigs.bookBuildingPeriodDuration,
                paymentPeriod
            );
        }

        if (pool == Pool.B) {
            poolAmountsAndRates = abi.encode(
                minRate,
                maxRate,
                rateSpacing,
                targetOriginationAmount,
                poolBConfigs.lateRepaymentFeeRate,
                poolBConfigs.cancellationFeePc,
                minDepositAmount,
                minOriginationAmount
            );

            poolDurations = abi.encode(
                poolBConfigs.loanDuration,
                poolBConfigs.repaymentPeriodDuration,
                poolBConfigs.loanOriginationDuration,
                poolBConfigs.bookBuildingPeriodDuration,
                paymentPeriod
            );
        }

        factoryRegistryProxy.deployProductInstance(
            LOAN_PRODUCT_ID,
            uniquePoolIdentifier,
            custodianConfig,
            feesControllerConfig,
            poolAmountsAndRates,
            poolDurations,
            name,
            symbol
        );
        poolAddress = factoryRegistryProxy.productInstances(uniquePoolIdentifier);
        vm.stopPrank();
    }
}
