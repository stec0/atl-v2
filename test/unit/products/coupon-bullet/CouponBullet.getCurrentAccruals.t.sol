// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract CouponBulletGetCurrentAccrualTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletGetCurrentAccrualTest contract');
    }

    function testGetCurrentAccrualMultiplePositionsFullFillPartialFillZeroFillManyStagesInLoanCycle(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount,
        uint256 timeSkipped,
        uint256 timeAfterMaturity
    ) public {
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        assertApproxEqAbs(couponBulletB.getCurrentAccruals(), 0, 0);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();
        assertApproxEqAbs(couponBulletB.getCurrentAccruals(), 0, 0);

        timeSkipped = bound(timeSkipped, paymentPeriod, poolBConfigs.loanDuration / 3);
        timeAfterMaturity = bound(timeAfterMaturity, 1, paymentPeriod);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo + ONE, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        couponBulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        couponBulletB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        couponBulletB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        couponBulletB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        assertApproxEqAbs(couponBulletB.getCurrentAccruals(), 0, 0);

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);

        assertApproxEqAbs(couponBulletB.getCurrentAccruals(), 0, 0);

        skip(timeSkipped);
        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
        uint256 expectedPaymentAmountTickOne = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        uint256 expectedPaymentAmountTickTwo = depositTwo.mul((_6p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        uint256 expectedPaymentAmountTickThree = (borrowAmount - depositOne - depositTwo).mul(
            (_7p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        assertApproxEqAbs(
            couponBulletB.getCurrentAccruals(),
            (timeSkipped / paymentPeriod) *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree) +
                ((timeSkipped - (timeSkipped / paymentPeriod) * paymentPeriod) *
                    (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree)) /
                paymentPeriod,
            5
        );

        skip(timeSkipped);

        assertApproxEqAbs(
            couponBulletB.getCurrentAccruals(),
            (((2 * timeSkipped) / paymentPeriod)) *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree) +
                ((2 * timeSkipped - ((2 * timeSkipped) / paymentPeriod) * paymentPeriod) *
                    (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree)) /
                paymentPeriod,
            5
        );

        skip(poolBConfigs.loanDuration - 2 * timeSkipped);

        assertApproxEqAbs(
            couponBulletB.getCurrentAccruals(),
            totalPaymentCount *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree),
            5
        );

        skip(timeAfterMaturity);

        assertApproxEqAbs(
            couponBulletB.getCurrentAccruals(),
            totalPaymentCount *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree) +
                (borrowAmount * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE),
            5
        );

        vm.prank(borrower, borrower);
        couponBulletB.repay();
        assertApproxEqAbs(couponBulletB.getCurrentAccruals(), 0, 0);
    }
}
