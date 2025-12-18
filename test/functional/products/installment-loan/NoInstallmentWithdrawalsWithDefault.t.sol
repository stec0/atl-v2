// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/roles-manager/CentralRolesManager.sol';

import './InstallmentLoanDeployment.sol';

// Scenario:
//  - Lenders deposit in tick
//  - Partial borrow
//  - Borrower pays Installments
//  - Borrower defaults
//  - Lenders withdraw the withdrawable part of their positions

contract NoInstallmentWithdrawalsWithDefault is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    address ilAddress;
    struct ActionData {
        uint256 rateOne;
        uint256 depositOne;
    }

    struct VerificationData {
        uint256 balanceCustodian;
        uint256 balanceLenderOne;
        uint256 balanceBorrower;
    }

    ActionData actionData;
    VerificationData verificationData;

    uint256 startBalance;
    uint256 startTime;

    bytes32[] proof;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({rateOne: ONE / 10, depositOne: 2 * ONE});

        // top up balances
        startBalance = 10 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        startTime = block.timestamp;
        ilAddress = createPool();
    }

    function test() external {
        // deposits
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            installmentLoan: InstallmentLoan(ilAddress)
        });
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            installmentLoan: InstallmentLoan(ilAddress)
        });

        // start of the loan, everything goes as expected for now, borrow and installments payment
        allowBorrower({
            governance: governance,
            borrower: borrower,
            installmentLoan: InstallmentLoan(ilAddress),
            poolId: instanceId
        });
        skip(1 hours + 1);
        enableOriginationPhase({governance: governance, installmentLoan: InstallmentLoan(ilAddress)});
        borrowFromIl({borrower: borrower, amount: actionData.depositOne, installmentLoan: InstallmentLoan(ilAddress)});
        uint256 installmentRate = uint256(actionData.rateOne).mul(1 weeks).div(365 days);
        uint256 expectedInstallmentPaid = actionData.depositOne.mul(ONE + installmentRate * 10) / 10;

        skip(5 weeks);
        payInstallment({
            borrower: borrower,
            installmentLoan: InstallmentLoan(ilAddress),
            amount: 5 * expectedInstallmentPaid,
            token: token
        });

        // deploy, start and execute default procedure
        vm.startPrank(governance, governance);
        ManagedNonStandardRepaymentModule nonStandardRepayment = new ManagedNonStandardRepaymentModule(
            'Default',
            'DEF',
            ilAddress
        );
        CentralRolesManager(rolesManager).linkContractToPool(address(nonStandardRepayment), instanceId);
        CentralRolesManager(rolesManager).grantRole(
            CentralRolesManager(rolesManager).OPERATOR_ROLE(),
            address(nonStandardRepayment)
        );
        InstallmentLoan(ilAddress).startNonStandardProcedure(
            address(nonStandardRepayment),
            InstallmentLoan(ilAddress).NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(InstallmentLoan(ilAddress).NON_STANDARD_MIN_TIMELOCK_DELAY());
        InstallmentLoan(ilAddress).executeTimelock();
        vm.stopPrank();

        // initiate default
        skip(5 weeks);
        vm.prank(governance, governance);
        nonStandardRepayment.toggleActivateModule();

        // withdraw withdrawable position part
        bytes32 leaf = keccak256(abi.encode(0, 1 ether));
        proof.push(leaf);
        nonStandardWithdraw({
            positionId: 0,
            lender: lenderOne,
            nonStandardRepayment: address(nonStandardRepayment),
            compensationAmount: 0,
            proof: proof,
            installmentLoan: InstallmentLoan(ilAddress)
        });
        nonStandardWithdraw({
            positionId: 1,
            lender: lenderOne,
            nonStandardRepayment: address(nonStandardRepayment),
            compensationAmount: 0,
            proof: proof,
            installmentLoan: InstallmentLoan(ilAddress)
        });

        // token balances assertions
        assertApproxEqAbs(
            token.balanceOf(lenderOne),
            startBalance - actionData.depositOne + 5 * expectedInstallmentPaid,
            0
        );
        assertApproxEqAbs(
            token.balanceOf(borrower),
            startBalance + actionData.depositOne - 5 * expectedInstallmentPaid,
            0
        );
        assertApproxEqAbs(token.balanceOf(address(nonStandardRepayment)), 0, 0);
    }
}
