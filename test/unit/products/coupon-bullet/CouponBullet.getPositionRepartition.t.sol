// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract CouponBulletGetPositionRepartitionTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;
    uint256 expectedPaymentAmountTickOne;
    uint256 expectedPaymentAmountTickTwo;
    uint256 expectedPaymentAmountTickThree;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletGetPositionRepartitionTest contract');
    }

    function testGetPositionRepartitionMultiplePositionsFullFillPartialFillZeroFill(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount,
        uint256 couponsToPay
    ) public {
        couponsToPay = bound(couponsToPay, 1, poolAConfigs.loanDuration / paymentPeriod - 1);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = couponBulletA.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        uint256 positionFour = couponBulletA.deposit(_8p, depositFour, lenderFour);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        (uint256 withdrawable, uint256 borrowedAmount) = couponBulletA.getPositionRepartition(positionOne);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositOne, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositTwo, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionThree);
        assertApproxEqAbs(
            withdrawable,
            depositThree - (borrowAmount - depositOne - depositTwo),
            1,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(
            borrowedAmount,
            borrowAmount - depositTwo - depositOne,
            1,
            'positionRepartion borrowedAmount'
        );

        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionFour);
        assertApproxEqAbs(withdrawable, depositFour, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, 0, 1, 'positionRepartion borrowedAmount');

        skip(couponsToPay * paymentPeriod);
        expectedPaymentAmountTickOne = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        expectedPaymentAmountTickTwo = depositTwo.mul((_6p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        expectedPaymentAmountTickThree = (borrowAmount - depositOne - depositTwo).mul(
            (_7p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            couponsToPay,
            couponsToPay *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree),
            0
        );
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionOne);
        assertApproxEqAbs(
            withdrawable,
            couponsToPay * expectedPaymentAmountTickOne,
            1,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(borrowedAmount, depositOne, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(
            withdrawable,
            couponsToPay * expectedPaymentAmountTickTwo,
            1,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(borrowedAmount, depositTwo, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionThree);
        assertApproxEqAbs(
            withdrawable,
            depositThree - (borrowAmount - depositOne - depositTwo) + couponsToPay * expectedPaymentAmountTickThree,
            5,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(
            borrowedAmount,
            borrowAmount - depositTwo - depositOne,
            1,
            'positionRepartion borrowedAmount'
        );

        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionFour);
        assertApproxEqAbs(withdrawable, depositFour, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, 0, 1, 'positionRepartion borrowedAmount');
    }

    function testGetPositionRepartitionAfterRepay() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, 10 ether, lenderOne);

        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = couponBulletA.deposit(_6p, 10 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletA.borrow(10 ether, borrower);

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        couponBulletA.repay();

        expectedPaymentAmountTickOne = uint256(10 ether).mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        (uint256 withdrawable, uint256 borrowedAmount) = couponBulletA.getPositionRepartition(positionOne);
        assertEq(withdrawable, 10 ether + (poolAConfigs.loanDuration / paymentPeriod) * expectedPaymentAmountTickOne);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionTwo);
        assertEq(withdrawable, 10 ether);
        assertEq(borrowedAmount, 0);
    }

    function testGetPositionRepartitionNotBorrowedMultiplePositions(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree
    ) public {
        depositOne = bound(depositOne, minDepositAmount, HUNDRED_BILLION);
        depositTwo = bound(depositTwo, minDepositAmount, HUNDRED_BILLION);
        depositThree = bound(depositThree, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = couponBulletA.deposit(_7p, depositThree, lenderThree);

        (uint256 withdrawable, uint256 borrowedAmount) = couponBulletA.getPositionRepartition(positionOne);
        assertEq(withdrawable, depositOne);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionTwo);
        assertEq(withdrawable, depositTwo);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = couponBulletA.getPositionRepartition(positionThree);
        assertEq(withdrawable, depositThree);
        assertEq(borrowedAmount, 0);
    }

    function testGetPositionRepartitionPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        couponBulletA.withdraw(positionId, withdrawAmount);

        (uint256 withdrawable, uint256 borrowedAmount) = couponBulletA.getPositionRepartition(positionId);
        assertEq(withdrawable, depositAmount - withdrawAmount);
        assertEq(borrowedAmount, 0);
    }
}
