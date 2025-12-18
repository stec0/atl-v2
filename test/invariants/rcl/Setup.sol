// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'test/utils/Setup.sol';
import 'test/unit/mocks/FreeERC20.sol';
import './bounded/BoundedHandler.sol';
import './unbounded/UnboundedHandler.sol';

import 'test/utils/EnvGetter.sol';

contract Setup is RevolvingCreditLineFixture, EnvGetter {
    address boundedHandler;
    address unboundedHandler;
    uint256 public currentTimestamp;

    uint256 _1p;
    uint256 _5p;
    uint256 _15p;
    uint256 ONE;

    uint256 minRate;
    uint256 maxRate;
    uint256 minDepositAmount;
    uint256 withdrawalFeesRate;
    uint256 exitFeesInflectionThreshold;
    uint256 exitFeesMinRate;
    uint256 exitFeesInflectionRate;
    uint256 exitFeesMaxRate;
    uint256 borrowingFeesRate;
    uint256 interestFeesRate;
    uint256 maxBorrowableAmount;
    uint256 repaymentPeriod;
    uint256 loanDuration;
    uint256 lateRepaymentFeeRate;

    IPoolCustodian custodian;

    FreeERC20 token;
    RevolvingCreditLine revolvingCreditLineInstance;

    /*//////////////////////////////////////////////////////////////
                                SETUP
    //////////////////////////////////////////////////////////////*/

    function setUp() public virtual override {
        super.setUp();
        token = new FreeERC20();

        ONE = 10 ** FreeERC20(token).decimals();
        _1p = ONE / 100;
        _5p = (5 * ONE) / 100;
        _15p = (15 * ONE) / 100;

        minDepositAmount = getMinDepositAmount(ONE);
        withdrawalFeesRate = getWithdrawalFeeRate(ONE);
        exitFeesInflectionThreshold = getExitFeesInflectionThreshold(ONE);
        exitFeesMinRate = getExitFeesMinRate(ONE);
        exitFeesInflectionRate = getExitFeesInflectionRate(ONE);
        exitFeesMaxRate = getExitFeesMaxRate(ONE);
        borrowingFeesRate = getBorrowingFeesRate(ONE);
        interestFeesRate = getInterestFeesRate(ONE);
        maxBorrowableAmount = getMaxBorrowableAmount(ONE);
        repaymentPeriod = getRepaymentPeriod();
        loanDuration = getLoanDuration();
        lateRepaymentFeeRate = getLateRepaymentFeeRate(ONE);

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
        bytes memory parametersConfig = abi.encode(
            maxBorrowableAmount,
            _5p,
            _15p,
            _1p,
            repaymentPeriod,
            loanDuration,
            lateRepaymentFeeRate,
            minDepositAmount
        );
        string memory uniquePoolIdentifier = 'BorrowerABC+RCL';

        vm.prank(governance);
        rolesManager.grantRole(keccak256('PRODUCT_FACTORY_ROLE'), address(rclFactory));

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
        rolesManager = CentralRolesManager(address(revolvingCreditLineInstance.getRolesManager()));
        custodian = IPoolCustodian(address(revolvingCreditLineInstance.CUSTODIAN()));
        rolesManager.linkContractToPool(address(revolvingCreditLineInstance), uniquePoolIdentifier);
        rolesManager.togglePoolSpecificLender(uniquePoolIdentifier);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.stopPrank();

        vm.label(address(token), 'PoolToken Contract');
        vm.label(address(revolvingCreditLineInstance), 'RevolvingCreditLineInstance');
        vm.label(address(rolesManager), 'RolesManager');
        vm.label(address(feesController), 'FeesController');

        unboundedHandler = address(
            new UnboundedHandler(
                address(revolvingCreditLineInstance),
                FreeERC20(token).decimals(),
                minDepositAmount,
                maxBorrowableAmount,
                governance,
                loanDuration,
                repaymentPeriod,
                token,
                keccak256(abi.encode(uniquePoolIdentifier))
            )
        );
        boundedHandler = address(
            new BoundedHandler(
                address(revolvingCreditLineInstance),
                address(this),
                FreeERC20(token).decimals(),
                minDepositAmount,
                maxBorrowableAmount,
                governance,
                loanDuration,
                repaymentPeriod,
                token,
                keccak256(abi.encode(uniquePoolIdentifier))
            )
        );
    }

    /*//////////////////////////////////////////////////////////////
                            TIMESTAMP UTILS
    //////////////////////////////////////////////////////////////*/

    modifier useCurrentTimestamp() {
        vm.warp(currentTimestamp);
        _;
    }

    function setCurrentTimestamp(uint256 currentTimestamp_) external {
        currentTimestamp = currentTimestamp_;
    }
}
