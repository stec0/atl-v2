// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract CouponBulletGetPositionCurrentValueTest is CouponBulletDeployment {
    using FixedPointMathLib for uint256;
    /// @dev use state variable to avoid stack too deep
    uint256 positionValue;
    uint256 expectedPaymentAmountTickOne;
    uint256 expectedPaymentAmountTickTwo;
    uint256 expectedPaymentAmountTickThree;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'CouponBulletGetPositionCurrentValueTest contract');
    }

    function testGetPositionCurrentValueMultiplePositionsFullFillPartialFillZeroFill(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount,
        uint256 couponsToPay
    ) public {
        couponsToPay = bound(couponsToPay, 1, (poolBConfigs.loanDuration / 2) / paymentPeriod - 1);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo + ONE, depositOne + depositTwo + depositThree);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = couponBulletB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        couponBulletB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);

        // Positions values right after borrow
        positionValue = couponBulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne, 1);
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo, 1);
        positionValue = couponBulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(positionValue, depositThree, 1);
        positionValue = couponBulletB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);

        expectedPaymentAmountTickOne = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        expectedPaymentAmountTickTwo = depositTwo.mul((_6p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        expectedPaymentAmountTickThree = (borrowAmount - depositOne - depositTwo).mul(
            (_7p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE
        );

        skip(couponsToPay * paymentPeriod);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            couponsToPay,
            couponsToPay *
                (expectedPaymentAmountTickOne + expectedPaymentAmountTickTwo + expectedPaymentAmountTickThree),
            0
        );
        vm.prank(borrower, borrower);
        couponBulletB.makePaymentsDue();

        positionValue = couponBulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne + depositOne.mul(couponsToPay * expectedPaymentAmountTickOne).div(depositOne),
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo + depositTwo.mul(couponsToPay * expectedPaymentAmountTickTwo).div(depositTwo),
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree + depositThree.mul(couponsToPay * expectedPaymentAmountTickThree).div(depositThree),
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);
        vm.prank(borrower, borrower);
        skip(couponsToPay * paymentPeriod);

        positionValue = couponBulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne +
                depositOne.mul(couponsToPay * expectedPaymentAmountTickOne).div(depositOne) +
                couponsToPay *
                expectedPaymentAmountTickOne,
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo +
                depositTwo.mul(couponsToPay * expectedPaymentAmountTickTwo).div(depositTwo) +
                couponsToPay *
                expectedPaymentAmountTickTwo,
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree +
                depositThree.mul(couponsToPay * expectedPaymentAmountTickThree).div(depositThree) +
                couponsToPay *
                expectedPaymentAmountTickThree,
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);
        vm.prank(borrower, borrower);
        couponBulletB.makePaymentsDue();

        vm.roll(2);
        vm.prank(lenderOne, lenderOne);
        couponBulletB.withdraw(positionOne);
        vm.prank(lenderTwo, lenderTwo);
        couponBulletB.withdraw(positionTwo);
        vm.prank(lenderThree, lenderThree);
        couponBulletB.withdraw(positionThree);

        positionValue = couponBulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne, 1);
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo, 1);
        positionValue = couponBulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(positionValue, depositThree - (depositOne + depositTwo + depositThree - borrowAmount), 1);
        positionValue = couponBulletB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);

        skip(poolBConfigs.loanDuration - 2 * couponsToPay * paymentPeriod);
        vm.prank(borrower, borrower);
        couponBulletB.repay();
        positionValue = couponBulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne +
                depositOne
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * couponsToPay) * expectedPaymentAmountTickOne
                    )
                    .div(depositOne),
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo +
                depositTwo
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * couponsToPay) * expectedPaymentAmountTickTwo
                    )
                    .div(depositTwo),
            100
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree -
                (depositOne + depositTwo + depositThree - borrowAmount) +
                depositThree
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * couponsToPay) *
                            expectedPaymentAmountTickThree
                    )
                    .div(depositThree),
            100
        );
    }

    function testGetPositionCurrentValueAfterLateRepay(uint256 depositOne, uint256 depositTwo) public {
        // Permissions
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB));
        rolesManagerA.grantRole(role, borrower);

        vm.prank(borrower, borrower);
        couponBulletB.enableBookBuildingPhase();

        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        uint256 borrowAmount = depositOne + depositTwo;
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = couponBulletB.deposit(_6p, depositTwo, lenderTwo);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        couponBulletB.borrow(borrowAmount, borrower);
        uint256 timeAfterMaturity = 1 hours;

        skip(poolBConfigs.loanDuration + timeAfterMaturity);

        // Repay
        vm.prank(borrower, borrower);
        couponBulletB.repay();

        expectedPaymentAmountTickOne = depositOne.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);
        expectedPaymentAmountTickTwo = depositTwo.mul((_6p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        positionValue = couponBulletB.getPositionCurrentValue(positionOne);

        assertApproxEqAbs(
            positionValue,
            depositOne +
                (depositOne * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE) +
                depositOne.mul((poolBConfigs.loanDuration / paymentPeriod) * expectedPaymentAmountTickOne).div(
                    depositOne
                ),
            1
        );
        positionValue = couponBulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo +
                (depositTwo * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE) +
                depositTwo.mul((poolBConfigs.loanDuration / paymentPeriod) * expectedPaymentAmountTickTwo).div(
                    depositTwo
                ),
            1
        );
    }

    function testGetPositionCurrentValueNotBorrowedMultiplePositions(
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

        positionValue = couponBulletA.getPositionCurrentValue(positionOne);
        assertEq(positionValue, depositOne);
        positionValue = couponBulletA.getPositionCurrentValue(positionTwo);
        assertEq(positionValue, depositTwo);
        positionValue = couponBulletA.getPositionCurrentValue(positionThree);
        assertEq(positionValue, depositThree);
    }

    function testGetPositionCurrentValuePartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        couponBulletA.withdraw(positionId, withdrawAmount);

        positionValue = couponBulletA.getPositionCurrentValue(positionId);
        assertEq(positionValue, depositAmount - withdrawAmount);
    }

    function testGetPositionCurrentValueDoesNotChangeAfterNonStandardProcedureInitiated(
        uint256 depositAmount,
        uint256 couponsToPay,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minOriginationAmount * 2, targetOriginationAmount);
        couponsToPay = bound(couponsToPay, 1, (poolAConfigs.loanDuration / 2) / paymentPeriod);
        borrowAmount = bound(borrowAmount, depositAmount / 2, depositAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = couponBulletA.deposit(_5p, depositAmount, lenderOne);

        positionValue = couponBulletA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositAmount, 0);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower); // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        couponBulletA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        couponBulletA.borrow(borrowAmount, borrower);

        expectedPaymentAmountTickOne = borrowAmount.mul((_5p * ONE * paymentPeriod) / SECONDS_PER_YEAR / ONE);

        skip(couponsToPay * paymentPeriod);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, couponsToPay, couponsToPay * expectedPaymentAmountTickOne, 0);
        vm.prank(borrower, borrower);
        couponBulletA.makePaymentsDue();

        positionValue = couponBulletA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositAmount + couponsToPay * expectedPaymentAmountTickOne, 2);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(couponBulletA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        couponBulletA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        couponBulletA.executeTimelock();
        vm.stopPrank();

        uint256 timeIntoLoanDuration = couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() + couponsToPay * paymentPeriod;
        uint256 timeIntoCurrentPayment = timeIntoLoanDuration - (timeIntoLoanDuration / paymentPeriod) * paymentPeriod;

        positionValue = couponBulletA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositAmount -
                borrowAmount +
                borrowAmount +
                couponsToPay *
                expectedPaymentAmountTickOne +
                (couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() / paymentPeriod) *
                expectedPaymentAmountTickOne +
                (expectedPaymentAmountTickOne * timeIntoCurrentPayment) /
                paymentPeriod,
            100
        );

        skip(2 * paymentPeriod);

        positionValue = couponBulletA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositAmount -
                borrowAmount +
                borrowAmount +
                couponsToPay *
                expectedPaymentAmountTickOne +
                (couponBulletA.NON_STANDARD_MIN_TIMELOCK_DELAY() / paymentPeriod) *
                expectedPaymentAmountTickOne +
                (expectedPaymentAmountTickOne * timeIntoCurrentPayment) /
                paymentPeriod,
            100
        );
    }
}
