// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/PoolCustodian.sol';
import 'src/periphery/migration/V2Migration.sol';
import '../../products/revolving-credit-line/RevolvingCreditLineDeployment.sol';

contract V2MigrationAfterBorrowWithFees is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    /// @dev holding some variable in storage to avoid stack too deep
    address originRclAddress;
    address destinationRclAddress;
    V2Migration migration;

    struct ActionData {
        uint256 rate;
        uint256 deposit;
        uint256 borrow;
    }
    uint256 startBalance;
    ActionData actionData;
    uint256 withdrawalFeesRate;
    uint256 interestFeesRate;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({rate: (10 * ONE) / 100, deposit: 10e6 * ONE, borrow: 10e6 * ONE});

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        withdrawalFeesRate = ONE / 1000;
        interestFeesRate = ONE / 10;
        uint256 exitFeesInflectionThreshold = (8 * ONE) / 10;
        uint256 exitFeesMinRate = 0;
        uint256 exitFeesInflectionRate = (8 * ONE) / 100;
        uint256 exitFeesMaxRate = ONE / 10;
        uint256 borrowingFeesRate = ONE / 100;
        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );
        originRclAddress = createPool('', feesControllerConfig, 'BorrowerA+RCL1');
        destinationRclAddress = createPool('', feesControllerConfig, 'BorrowerA+RCL2');
        migration = new V2Migration(RevolvingCreditLine(originRclAddress), RevolvingCreditLine(destinationRclAddress));

        vm.startPrank(governance);
        CentralRolesManager originRolesManager = CentralRolesManager(
            address(RevolvingCreditLine(originRclAddress).getRolesManager())
        );
        CentralRolesManager destinationRolesManager = CentralRolesManager(
            address(RevolvingCreditLine(destinationRclAddress).getRolesManager())
        );
        bytes32 OPERATOR_ROLE = originRolesManager.OPERATOR_ROLE();
        bytes32 LENDER_ALLOWER_ROLE = originRolesManager.LENDER_ALLOWER_ROLE();
        bytes32 LENDER_ROLE = originRolesManager.LENDER_ROLE();
        originRolesManager.grantRole(OPERATOR_ROLE, address(migration));
        destinationRolesManager.grantRole(LENDER_ALLOWER_ROLE, governance);
        destinationRolesManager.grantRole(LENDER_ROLE, address(migration));
        destinationRolesManager.grantRole(LENDER_ROLE, lenderOne);
        vm.stopPrank();
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.deposit,
            rate: actionData.rate,
            lender: lenderOne,
            rcl: originRclAddress
        });

        skip(1 days);

        allowBorrowerAndRepayerForPool({
            governance: governance,
            borrower: borrower,
            rcl: originRclAddress,
            poolId: 'BorrowerA+RCL1'
        });
        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: originRclAddress});

        skip(10 weeks);

        repay({borrower: borrower, rcl: originRclAddress, token: token, amount: 11e6 * ONE});

        skip(1 weeks);

        vm.startPrank(lenderOne, lenderOne);
        RevolvingCreditLine(originRclAddress).approve(address(migration), 0);
        migration.migrate(0);
        vm.stopPrank();

        skip(1 weeks);

        withdraw({lender: lenderOne, rcl: destinationRclAddress, positionId: 0});

        uint256 expectedAccruals = accrualsFor(actionData.deposit, 10 weeks, actionData.rate);
        uint256 interestFees = expectedAccruals.mul(interestFeesRate);
        uint256 expectedFinalPositionValueBeforeWithdrawalFees = actionData.deposit + expectedAccruals - interestFees;
        uint256 firstWithdrawalFees = expectedFinalPositionValueBeforeWithdrawalFees.mul(withdrawalFeesRate);
        uint256 secondWithdrawalFees = (expectedFinalPositionValueBeforeWithdrawalFees - firstWithdrawalFees).mul(
            withdrawalFeesRate
        );
        uint256 expectedFinalPositionValue = expectedFinalPositionValueBeforeWithdrawalFees -
            firstWithdrawalFees -
            secondWithdrawalFees;

        assertErc20Balance({
            expectedBalance: startBalance - actionData.deposit + expectedFinalPositionValue,
            account: lenderOne,
            token: token,
            errorMargin: 10
        });

        assertEmptyCustodian(custodian, 10);
    }
}
