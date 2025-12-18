// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import 'forge-std/Vm.sol';
import 'forge-std/Test.sol';

import '../../../src/common/fees/CentralFeesController.sol';
import '../../../src/common/roles-manager/CentralRolesManager.sol';
import '../../../src/common/custodian/PoolCustodian.sol';
import '../../../src/interfaces/IPool.sol';
import '../mocks/FreeERC20.sol';

contract CentralFeeControllerTest is Test {
    event WithdrawalFeesRegistered(address pool, address token, uint256 amount);
    event ExitFeesRegistered(address pool, address token, uint256 amount, uint256 rate);
    event BorrowingFeesRegistered(address pool, address token, uint256 amount);
    event InterestFeesRegistered(address pool, address token, uint256 amount);
    event DueFeesPulled(address pool, address token, uint256 feesPulledForGovernance, uint256 feesPulledForPartner);
    event PoolInitialized(address managedPool);
    event PartnerSet(address partner);
    event PartnerFeeShareSet(uint256 partnerFeeShareInPercent);
    event WithdrawalFeesSet(address pool, uint256 withdrawalFeeRate);
    event ExitFeesInflectionThresholdSet(address pool, uint256 exitFeesInflectionThreshold);
    event ExitFeesInflectionRateSet(address pool, uint256 exitFeesInflectionRate);
    event ExitFeesMinRateSet(address pool, uint256 exitFeesMinRate);
    event ExitFeesMaxRateSet(address pool, uint256 exitFeesMaxRate);
    event BorrowingFeesRateSet(address pool, uint256 borrowingFeesRate);
    event InterestFeesRateSet(address pool, uint256 interestFeesRate);
    event GovernanceFeesWithdrawn(address token, uint256 amount, address to);
    event PartnerFeesWithdrawn(address token, uint256 amount, address to);

    using FixedPointMathLib for uint256;
    using stdStorage for StdStorage;

    address pool = address(11);
    address governance = address(2);
    address lender = address(3);
    address partner = address(3);

    uint256 ONE;

    uint256 withdrawalFeesRate = 0.001 ether;
    uint256 exitFeesInflectionThreshold = 0.5 ether;
    uint256 exitFeesMinRate = 0.02 ether;
    uint256 exitFeesInflectionRate = 0.05 ether;
    uint256 exitFeesMaxRate = 0.2 ether;
    uint256 borrowingFeesRate = 0.001 ether;
    uint256 interestFeesRate = 0.01 ether;
    uint256 HUNDRED_BILLION;
    uint256 loanDuration;

    CentralRolesManager rolesManager;
    CentralFeesController feesController;
    PoolCustodian custodian;
    FreeERC20 token;

    function setUp() public {
        vm.label(address(this), 'CentralFeesController tests');
        rolesManager = new CentralRolesManager(governance);
        token = new FreeERC20();

        custodian = new PoolCustodian(rolesManager, token);

        feesController = new CentralFeesController(rolesManager);

        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        loanDuration = 100 days;

        vm.mockCall(pool, abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(custodian));
        vm.mockCall(pool, abi.encodeWithSelector(IPool.getLoanDuration.selector), abi.encode(loanDuration));
        vm.prank(governance);
        feesController.initializePool(feesControllerConfig, pool);

        (, , , , , , , , ONE, , ) = feesController.poolFeesData(pool);
        FixedPointMathLib.setDenominator(ONE);
        HUNDRED_BILLION = 10e12 * ONE;
    }

    function testGetInterestFeesRateRevertOnlyPool() public {
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.getInterestFeesRate();
    }

    function testGetInterestFeesOnlyPoolSuccess() public {
        vm.prank(pool, pool);
        uint256 actualInterestFeesRate = feesController.getInterestFeesRate();
        assert(interestFeesRate == actualInterestFeesRate);
    }

    function testGetInterestFeesDifferentSignatureSuccess() public view {
        uint256 actualInterestFeesRate = feesController.getInterestFeesRate(pool);
        assert(interestFeesRate == actualInterestFeesRate);
    }

    function testGetBorrowingFeesRateRevertOnlyPool() public {
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.getBorrowingFeesRate();
    }

    function testGetBorrowingFeesOnlyPoolSuccess() public {
        vm.prank(pool, pool);
        uint256 actualBorrowingFeesRate = feesController.getBorrowingFeesRate();
        assert(borrowingFeesRate == actualBorrowingFeesRate);
    }

    function testGetBorrowingFeesDifferentSignatureSuccess() public view {
        uint256 actualBorrowingFeesRate = feesController.getBorrowingFeesRate(pool);
        assert(borrowingFeesRate == actualBorrowingFeesRate);
    }

    function testRegisterWithdrawalFeesRevertOnlyPool(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.registerWithdrawalFees(amount);
    }

    function testRegisterWithdrawalFeesSuccess(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulUp(withdrawalFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit WithdrawalFeesRegistered(pool, address(token), expectedFees);

        vm.prank(pool, pool);
        feesController.registerWithdrawalFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);
    }

    function testRegisterExitFeesRevertOnlyPool(uint256 amount, uint256 timeUntilMaturity) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        timeUntilMaturity = bound(timeUntilMaturity, 0, 100 days);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.registerExitFees(amount, timeUntilMaturity);
    }

    function testRegisterExitFeesBeforeAndAtInflection(uint256 amount, uint256 timeUntilMaturity) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        timeUntilMaturity = bound(timeUntilMaturity, 0, 50 days);

        uint256 loanAdvancement = (ONE * (loanDuration - timeUntilMaturity)) / loanDuration;

        uint256 expectedRate = exitFeesInflectionRate +
            (exitFeesMaxRate - exitFeesInflectionRate).mul(loanAdvancement - exitFeesInflectionThreshold, ONE).div(
                ONE - exitFeesInflectionThreshold,
                ONE
            );

        uint256 expectedFees = amount.mulUp(expectedRate, ONE);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(pool, address(token), expectedFees, expectedRate);
        feesController.registerExitFees(amount, timeUntilMaturity);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);

        assert(expectedFees == feesInPool);
    }

    function testRegisterExitFeesAfterInflection(uint256 amount, uint256 timeUntilMaturity) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        timeUntilMaturity = bound(timeUntilMaturity, 50 days + 1, 100 days);

        uint256 loanAdvancement = (ONE * (loanDuration - timeUntilMaturity)) / loanDuration;

        uint256 expectedRate = exitFeesMinRate +
            (exitFeesInflectionRate - exitFeesMinRate).mul(loanAdvancement, ONE).div(exitFeesInflectionThreshold, ONE);

        uint256 expectedFees = amount.mulUp(expectedRate, ONE);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit ExitFeesRegistered(pool, address(token), expectedFees, expectedRate);
        feesController.registerExitFees(amount, timeUntilMaturity);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);

        assert(expectedFees == feesInPool);
    }

    function testRegisterBorrowingFeesRevertOnlyPool(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.registerBorrowingFees(amount);
    }

    function testRegisterBorrowingFeesSuccess(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulUp(borrowingFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit BorrowingFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);

        feesController.registerBorrowingFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);

        assert(expectedFees == feesInPool);
    }

    function testRegisterInterestFeesRevertOnlyPool(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.registerInterestFees(amount);
    }

    function testRegisterInterestFeesSuccess(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);

        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);

        assert(expectedFees == feesInPool);
    }

    function testPullDueFeesRevertOnlyPool() public {
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_POOL.selector));
        feesController.pullDueFees(address(token));
    }

    function testPullDueFeesSuccess(uint256 amount) public {
        amount = bound(amount, 0, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);

        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);

        assert(feesController.governanceFees(address(token)) == 0);

        vm.prank(pool, pool);
        token.approve(address(feesController), expectedFees);

        token.mint(pool, expectedFees);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit DueFeesPulled(pool, address(token), expectedFees, 0);
        feesController.pullDueFees(address(token));

        assert(feesController.governanceFees(address(token)) == expectedFees);

        (, , , , , , , feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(feesInPool == 0);
    }

    function testInitializePoolRevertOnlyGovernanceOrFactory() public {
        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        vm.prank(address(123456));
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_GOVERNANCE_OR_FACTORY.selector));
        feesController.initializePool(feesControllerConfig, pool);
    }

    function testInitializePoolAlreadyInitializedRevert() public {
        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_POOL_ALREADY_INITIALIZED.selector));
        vm.prank(governance, governance);
        feesController.initializePool(feesControllerConfig, pool);
    }

    function testInitializePoolSuccess() public {
        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );
        address newPool = address(123456);
        FreeERC20 newToken = new FreeERC20();
        PoolCustodian newCustodian = new PoolCustodian(rolesManager, newToken);

        vm.mockCall(newPool, abi.encodeWithSelector(IPool.CUSTODIAN.selector), abi.encode(newCustodian));
        vm.mockCall(newPool, abi.encodeWithSelector(IPool.getLoanDuration.selector), abi.encode(loanDuration));
        vm.expectEmit(true, true, false, true);
        emit PoolInitialized(newPool);
        vm.prank(governance, governance);
        feesController.initializePool(feesControllerConfig, newPool);

        (
            uint256 actualWithdrawalFeesRate,
            uint256 actualExitFeesInflectionThreshold,
            uint256 actualExitFeesMinRate,
            uint256 actualExitFeesInflectionRate,
            uint256 actualExitMaxRate,
            uint256 actualBorrowingFeesRate,
            uint256 actualInterestFeesRate,
            ,
            uint256 actualONE,
            uint256 actualLoanDuration,
            address actualToken
        ) = feesController.poolFeesData(newPool);

        assert(actualWithdrawalFeesRate == withdrawalFeesRate);
        assert(actualExitFeesInflectionThreshold == exitFeesInflectionThreshold);
        assert(actualExitFeesMinRate == exitFeesMinRate);
        assert(actualExitFeesInflectionRate == exitFeesInflectionRate);
        assert(actualExitMaxRate == exitFeesMaxRate);
        assert(actualBorrowingFeesRate == borrowingFeesRate);
        assert(actualInterestFeesRate == interestFeesRate);
        assert(actualONE == 10 ** 18);
        assert(actualLoanDuration == loanDuration);
        assert(actualToken == address(newToken));

        assert(feesController.poolTokensExist(address(newToken)));
        assert(feesController.poolTokens(1) == address(newToken));
    }

    function testWithdrawGovernanceFeesOnlyGovernanceRevert() public {
        vm.prank(pool);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        feesController.withdrawGovernanceFees(governance);
    }

    function testWithdrawGovernanceFeesMultipleTokensSuccess(uint256 amount) public {
        amount = bound(amount, ONE, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);
        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);
        assert(feesController.governanceFees(address(token)) == 0);

        vm.prank(pool, pool);
        token.approve(address(feesController), expectedFees);
        token.mint(pool, expectedFees);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit DueFeesPulled(pool, address(token), expectedFees, 0);
        feesController.pullDueFees(address(token));

        assert(feesController.governanceFees(address(token)) == expectedFees);
        (, , , , , , , feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(feesInPool == 0);

        vm.prank(governance);
        vm.expectEmit(true, true, true, true);
        emit GovernanceFeesWithdrawn(address(token), expectedFees, governance);
        feesController.withdrawGovernanceFees(governance);

        assert(feesController.governanceFees(address(token)) == 0);
    }

    function testWithdrawGovernanceFeesForTokenOnlyGovernanceRevert() public {
        vm.prank(pool);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        feesController.withdrawGovernanceFeesForToken(address(token), governance);
    }

    function testWithdrawGovernanceFeesForTokenSuccess(uint256 amount) public {
        amount = bound(amount, ONE, HUNDRED_BILLION);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);
        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);
        assert(feesController.governanceFees(address(token)) == 0);

        vm.prank(pool, pool);
        token.approve(address(feesController), expectedFees);
        token.mint(pool, expectedFees);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit DueFeesPulled(pool, address(token), expectedFees, 0);
        feesController.pullDueFees(address(token));

        assert(feesController.governanceFees(address(token)) == expectedFees);
        (, , , , , , , feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(feesInPool == 0);

        vm.prank(governance);
        vm.expectEmit(true, true, true, true);
        emit GovernanceFeesWithdrawn(address(token), expectedFees, governance);
        feesController.withdrawGovernanceFeesForToken(address(token), governance);

        assert(feesController.governanceFees(address(token)) == 0);
    }

    function testWithdrawPartnerFeesOnlyPartnerRevert() public {
        vm.prank(pool);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_PARTNER.selector));
        feesController.withdrawPartnerFees(pool);
    }

    function testWithdrawPartnerFeesMultipleTokensSuccess(uint256 amount, uint256 partnerFeeShare) public {
        amount = bound(amount, ONE, HUNDRED_BILLION);
        partnerFeeShare = bound(partnerFeeShare, 1, ONE - 1);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);
        uint256 expectedPartnerFees = expectedFees.mulUp(partnerFeeShare, ONE);

        vm.startPrank(governance);
        feesController.setPartner(partner);
        feesController.setPartnerFeeShare(partnerFeeShare);
        vm.stopPrank();

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);
        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);
        assert(feesController.partnerFees(address(token)) == 0);

        vm.prank(pool, pool);
        token.approve(address(feesController), expectedFees);
        token.mint(pool, expectedFees);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit DueFeesPulled(pool, address(token), expectedFees - expectedPartnerFees, expectedPartnerFees);
        feesController.pullDueFees(address(token));

        assert(feesController.partnerFees(address(token)) == expectedPartnerFees);
        (, , , , , , , feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(feesInPool == 0);

        vm.prank(partner);
        vm.expectEmit(true, true, true, true);
        emit PartnerFeesWithdrawn(address(token), expectedPartnerFees, partner);
        feesController.withdrawPartnerFees(partner);

        assert(feesController.partnerFees(address(token)) == 0);
    }

    function testWithdrawPartnerFeesForTokenOnlyPartnerRevert() public {
        vm.prank(pool);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_ONLY_PARTNER.selector));
        feesController.withdrawPartnerFeesForToken(address(token), pool);
    }

    function testWithdrawPartnerFeesForTokenSuccess(uint256 amount, uint256 partnerFeeShare) public {
        amount = bound(amount, ONE, HUNDRED_BILLION);
        partnerFeeShare = bound(partnerFeeShare, 1, ONE - 1);
        uint256 expectedFees = amount.mulDown(interestFeesRate, ONE);
        uint256 expectedPartnerFees = expectedFees.mulUp(partnerFeeShare, ONE);

        vm.startPrank(governance);
        feesController.setPartner(partner);
        feesController.setPartnerFeeShare(partnerFeeShare);
        vm.stopPrank();

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRegistered(pool, address(token), expectedFees);
        vm.prank(pool, pool);
        feesController.registerInterestFees(amount);

        (, , , , , , , uint256 feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(expectedFees == feesInPool);
        assert(feesController.partnerFees(address(token)) == 0);

        vm.prank(pool, pool);
        token.approve(address(feesController), expectedFees);
        token.mint(pool, expectedFees);

        vm.prank(pool, pool);
        vm.expectEmit(true, true, false, true);
        emit DueFeesPulled(pool, address(token), expectedFees - expectedPartnerFees, expectedPartnerFees);
        feesController.pullDueFees(address(token));

        assert(feesController.partnerFees(address(token)) == expectedPartnerFees);
        (, , , , , , , feesInPool, , , ) = feesController.poolFeesData(pool);
        assert(feesInPool == 0);

        vm.prank(partner);
        vm.expectEmit(true, true, true, true);
        emit PartnerFeesWithdrawn(address(token), expectedPartnerFees, partner);
        feesController.withdrawPartnerFeesForToken(address(token), partner);

        assert(feesController.partnerFees(address(token)) == 0);
    }

    function testSetPartnerOnlyGovernanceRevert() public {
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setPartner(partner);
    }

    function testSetPartnerZeroAddressRevert() public {
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_PARTNER.selector));
        vm.prank(governance);
        feesController.setPartner(address(0));
    }

    function testSetPartnerSuccess() public {
        assert(feesController.partner() == address(0));

        vm.expectEmit(true, true, false, true);
        emit PartnerSet(partner);
        vm.prank(governance);
        feesController.setPartner(partner);

        assert(feesController.partner() == partner);
    }

    function testSetPartnerFeeShareOnlyGovernanceRevert(uint256 feeShare) public {
        feeShare = bound(feeShare, 0, ONE);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setPartnerFeeShare(feeShare);
    }

    function testSetPartnerFeeShareSuccess(uint256 feeShare) public {
        feeShare = bound(feeShare, 0, ONE);

        assert(feesController.partnerFeeShare() == 0);

        vm.expectEmit(true, true, false, true);
        emit PartnerFeeShareSet(feeShare);
        vm.prank(governance);
        feesController.setPartnerFeeShare(feeShare);

        assert(feesController.partnerFeeShare() == feeShare);
    }

    function testSetWithdrawalFeesRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setWithdrawalFeesRate(pool, feesRate);
    }

    function testSetWithdrawalFeesRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setWithdrawalFeesRate(pool, feesRate);
    }

    function testSetWithdrawalFeesRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (uint256 controllerWithdrawalFeesRate, , , , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerWithdrawalFeesRate == withdrawalFeesRate);

        vm.expectEmit(true, true, false, true);
        emit WithdrawalFeesSet(pool, feesRate);
        vm.prank(governance);
        feesController.setWithdrawalFeesRate(pool, feesRate);

        (controllerWithdrawalFeesRate, , , , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerWithdrawalFeesRate == feesRate);
    }

    function testSetExitFeesInflectionThresholdOnlyGovernanceRevert(uint256 threshold) public {
        threshold = bound(threshold, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setExitFeesInflectionThreshold(pool, threshold);
    }

    function testSetExitFeesInflectionThresholdWrongData(uint256 threshold) public {
        threshold = bound(threshold, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_INFLECTION_THRESHOLD.selector));
        vm.prank(governance);
        feesController.setExitFeesInflectionThreshold(pool, threshold);
    }

    function testSetExitFeesInflectionThresholdSuccess(uint256 threshold) public {
        threshold = bound(threshold, 0, ONE - 1);

        (, uint256 controllerExitFeesInflectionThreshold, , , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesInflectionThreshold == exitFeesInflectionThreshold);

        vm.expectEmit(true, true, false, true);
        emit ExitFeesInflectionThresholdSet(pool, threshold);
        vm.prank(governance);
        feesController.setExitFeesInflectionThreshold(pool, threshold);

        (, controllerExitFeesInflectionThreshold, , , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesInflectionThreshold == threshold);
    }

    function testSetExitFeesInflectionRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setExitFeesInflectionRate(pool, feesRate);
    }

    function testSetExitFeesInflectionRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setExitFeesInflectionRate(pool, feesRate);
    }

    function testSetExitFeesInflectionRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (, , , uint256 controllerExitFeesInflectionRate, , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesInflectionRate == exitFeesInflectionRate);

        vm.expectEmit(true, true, false, true);
        emit ExitFeesInflectionRateSet(pool, feesRate);
        vm.prank(governance);
        feesController.setExitFeesInflectionRate(pool, feesRate);

        (, , , controllerExitFeesInflectionRate, , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesInflectionRate == feesRate);
    }

    function testSetExitFeesMinRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setExitFeesMinRate(pool, feesRate);
    }

    function testSetExitFeesMinRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setExitFeesMinRate(pool, feesRate);
    }

    function testSetExitFeesMinRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (, , uint256 controllerExitFeesMinRate, , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesMinRate == exitFeesMinRate);

        vm.expectEmit(true, true, false, true);
        emit ExitFeesMinRateSet(pool, feesRate);
        vm.prank(governance);
        feesController.setExitFeesMinRate(pool, feesRate);

        (, , controllerExitFeesMinRate, , , , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesMinRate == feesRate);
    }

    function testSetExitFeesMaxRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setExitFeesMaxRate(pool, feesRate);
    }

    function testSetExitFeesMaxRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setExitFeesMaxRate(pool, feesRate);
    }

    function testSetExitFeesMaxRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (, , , , uint256 controllerExitFeesMaxRate, , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesMaxRate == exitFeesMaxRate);

        vm.expectEmit(true, true, false, true);
        emit ExitFeesMaxRateSet(pool, feesRate);
        vm.prank(governance);
        feesController.setExitFeesMaxRate(pool, feesRate);

        (, , , , controllerExitFeesMaxRate, , , , , , ) = feesController.poolFeesData(pool);
        assert(controllerExitFeesMaxRate == feesRate);
    }

    function testSetBorrowingFeesRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setBorrowingFeesRate(pool, feesRate);
    }

    function testSetBorrowingFeesRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setBorrowingFeesRate(pool, feesRate);
    }

    function testSetBorrowingFeesRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (, , , , , uint256 controllerBorrowingFeesRate, , , , , ) = feesController.poolFeesData(pool);
        assert(controllerBorrowingFeesRate == borrowingFeesRate);

        vm.expectEmit(true, true, false, true);
        emit BorrowingFeesRateSet(pool, feesRate);
        vm.prank(governance);
        feesController.setBorrowingFeesRate(pool, feesRate);

        (, , , , , controllerBorrowingFeesRate, , , , , ) = feesController.poolFeesData(pool);
        assert(controllerBorrowingFeesRate == feesRate);
    }

    function testSetInterestFeesRateOnlyGovernanceRevert(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);
        vm.expectRevert(abi.encodeWithSelector(IManaged.ONLY_GOVERNANCE.selector));
        vm.prank(pool);
        feesController.setInterestFeesRate(pool, feesRate);
    }

    function testSetInterestFeesRateWrongData(uint256 feesRate) public {
        feesRate = bound(feesRate, ONE, HUNDRED_BILLION);
        vm.expectRevert(abi.encodeWithSelector(CentralFeesController.FC_INVALID_FEE_RATE.selector));
        vm.prank(governance);
        feesController.setInterestFeesRate(pool, feesRate);
    }

    function testSetInterestFeesRateSuccess(uint256 feesRate) public {
        feesRate = bound(feesRate, 0, ONE - 1);

        (, , , , , , uint256 controllerInterestFeesRate, , , , ) = feesController.poolFeesData(pool);
        assert(controllerInterestFeesRate == interestFeesRate);

        vm.expectEmit(true, true, false, true);
        emit InterestFeesRateSet(pool, feesRate);
        vm.prank(governance);
        feesController.setInterestFeesRate(pool, feesRate);

        (, , , , , , controllerInterestFeesRate, , , , ) = feesController.poolFeesData(pool);
        assert(controllerInterestFeesRate == feesRate);
    }
}
