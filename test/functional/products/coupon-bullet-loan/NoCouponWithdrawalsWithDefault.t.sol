// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/roles-manager/CentralRolesManager.sol';

import './CouponBulletDeployment.sol';

// Scenario:
//  - Lenders deposit in tick
//  - Partial borrow
//  - Borrower pays Coupons
//  - Borrower defaults
//  - Lenders withdraw the withdrawable part of their positions

contract NoCouponWithdrawalsWithDefault is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    address cpAddress;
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
        cpAddress = createPool();
    }

    function test() external {
        // deposits
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            couponBullet: CouponBullet(cpAddress)
        });
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            couponBullet: CouponBullet(cpAddress)
        });

        // start of the loan, everything goes as expected for now, borrow and installments payment
        allowBorrower({
            governance: governance,
            borrower: borrower,
            couponBullet: CouponBullet(cpAddress),
            poolId: instanceId
        });
        skip(1 hours + 1);
        enableOriginationPhase({governance: governance, couponBullet: CouponBullet(cpAddress)});
        borrowFromCb({borrower: borrower, amount: actionData.depositOne, couponBullet: CouponBullet(cpAddress)});
        uint256 couponRate = uint256(actionData.rateOne).mul(1 weeks).div(365 days);
        uint256 expectedCouponPayment = actionData.depositOne.mul(couponRate);

        skip(5 weeks);
        payCoupon({
            borrower: borrower,
            couponBullet: CouponBullet(cpAddress),
            amount: 5 * expectedCouponPayment,
            token: token
        });

        // deploy, start and execute default procedure
        vm.startPrank(governance, governance);
        ManagedNonStandardRepaymentModule nonStandardRepayment = new ManagedNonStandardRepaymentModule(
            'Default',
            'DEF',
            cpAddress
        );
        CentralRolesManager(rolesManager).linkContractToPool(address(nonStandardRepayment), instanceId);
        CentralRolesManager(rolesManager).grantRole(
            CentralRolesManager(rolesManager).OPERATOR_ROLE(),
            address(nonStandardRepayment)
        );
        CouponBullet(cpAddress).startNonStandardProcedure(
            address(nonStandardRepayment),
            CouponBullet(cpAddress).NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(CouponBullet(cpAddress).NON_STANDARD_MIN_TIMELOCK_DELAY());
        CouponBullet(cpAddress).executeTimelock();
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
            couponBullet: CouponBullet(cpAddress)
        });
        nonStandardWithdraw({
            positionId: 1,
            lender: lenderOne,
            nonStandardRepayment: address(nonStandardRepayment),
            compensationAmount: 0,
            proof: proof,
            couponBullet: CouponBullet(cpAddress)
        });

        // token balances assertions
        assertApproxEqAbs(
            token.balanceOf(lenderOne),
            startBalance - actionData.depositOne + 5 * expectedCouponPayment,
            0
        );
        assertApproxEqAbs(
            token.balanceOf(borrower),
            startBalance + actionData.depositOne - 5 * expectedCouponPayment,
            0
        );
        assertApproxEqAbs(token.balanceOf(address(nonStandardRepayment)), 0, 0);
    }
}
