// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './CouponBulletDeployment.sol';

// Scenario:
//  - Lender one deposits in tick one
//  - Full borrow
//  - Borrower repays one coupon
//  - Lender one withdraws coupon
//  - Borrower repays one coupon
//  - Lender one withdraws coupon
//  - Borrower repays four coupons
//  - Repay at maturity
//  - Lender fully withdraws

contract MultipleCouponWithdrawalsBeforeFinalWithdraw is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    address cbAddress;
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

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({rateOne: ONE / 10, depositOne: 2 * ONE});

        // top up balances
        startBalance = 10 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
        setExpectedEndBalances();

        startTime = block.timestamp;
        cbAddress = createPool();
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.depositOne,
            rate: actionData.rateOne,
            lender: lenderOne,
            couponBullet: CouponBullet(cbAddress)
        });

        allowBorrower({
            governance: governance,
            borrower: borrower,
            couponBullet: CouponBullet(cbAddress),
            poolId: instanceId
        });
        skip(1 hours + 1);
        enableOriginationPhase({governance: governance, couponBullet: CouponBullet(cbAddress)});
        borrowFromCb({borrower: borrower, amount: actionData.depositOne, couponBullet: CouponBullet(cbAddress)});
        uint256 expectedCouponPaid = uint256(2 * ONE).mul(
            uint256((actionData.rateOne * uint256(1 weeks)) / (uint256(365 days)))
        );

        skip(1 weeks);
        vm.roll(1);
        payCoupon({
            borrower: borrower,
            couponBullet: CouponBullet(cbAddress),
            amount: expectedCouponPaid,
            token: token
        });
        withdraw({lender: lenderOne, couponBullet: CouponBullet(cbAddress), positionId: 0});

        skip(1 weeks);
        payCoupon({
            borrower: borrower,
            couponBullet: CouponBullet(cbAddress),
            amount: expectedCouponPaid,
            token: token
        });
        withdraw({lender: lenderOne, couponBullet: CouponBullet(cbAddress), positionId: 0});

        skip(4 weeks);
        payCoupon({
            borrower: borrower,
            couponBullet: CouponBullet(cbAddress),
            amount: expectedCouponPaid * 4,
            token: token
        });
        skip(4 weeks);
        repay({
            borrower: borrower,
            couponBullet: CouponBullet(cbAddress),
            token: token,
            amount: 2 * ONE + 4 * expectedCouponPaid
        });
        withdraw({lender: lenderOne, couponBullet: CouponBullet(cbAddress), positionId: 0});
        assertErc20Balance({expectedBalance: verificationData.balanceCustodian, account: custodian, token: token});
        assertErc20Balance({expectedBalance: verificationData.balanceBorrower, account: borrower, token: token});
        assertErc20Balance({expectedBalance: verificationData.balanceLenderOne, account: lenderOne, token: token});
    }

    function setExpectedEndBalances() internal {
        uint256 expectedCouponPayment = uint256(2 * ONE).mul(
            uint256((actionData.rateOne * uint256(1 weeks)) / (uint256(365 days)))
        );
        verificationData.balanceCustodian = 0;
        verificationData.balanceBorrower = startBalance - 10 * expectedCouponPayment;
        verificationData.balanceLenderOne = startBalance + 10 * expectedCouponPayment;
    }
}
