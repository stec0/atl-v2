// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract BulletGetPositionCurrentValueTest is BulletDeployment {
    using FixedPointMathLib for uint256;
    /// @dev use state variable to avoid stack too deep
    uint256 positionValue;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletGetPositionCurrentValueTest contract');
    }

    function testGetPositionCurrentValueMultiplePositionsFullFillPartialFillZeroFill(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount
    ) public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        uint256 positionFour = bulletB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);

        // Positions values right after borrow
        positionValue = bulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne, 1);
        positionValue = bulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo, 1);
        positionValue = bulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(positionValue, depositThree, 1);
        positionValue = bulletB.getPositionCurrentValue(positionFour);
        assertApproxEqAbs(positionValue, depositFour, 1);

        uint256 halfWayIntoRepaymentPeriod = poolBConfigs.loanDuration - poolBConfigs.repaymentPeriodDuration / 2;
        skip(halfWayIntoRepaymentPeriod);

        // Positions values during regular loan time
        positionValue = bulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne + accrualsFor(depositOne, halfWayIntoRepaymentPeriod, _5p, ONE), 1);
        positionValue = bulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo + accrualsFor(depositTwo, halfWayIntoRepaymentPeriod, _6p, ONE), 1);
        positionValue = bulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree + accrualsFor(borrowAmount - depositTwo - depositOne, halfWayIntoRepaymentPeriod, _7p, ONE),
            1
        );
        positionValue = bulletB.getPositionCurrentValue(positionFour);
        assertApproxEqAbs(positionValue, depositFour, 1);

        skip(poolBConfigs.repaymentPeriodDuration / 2);

        positionValue = bulletB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne + accrualsFor(depositOne, poolBConfigs.loanDuration, _5p, ONE), 1);
        positionValue = bulletB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo + accrualsFor(depositTwo, poolBConfigs.loanDuration, _6p, ONE), 1);
        positionValue = bulletB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree + accrualsFor(borrowAmount - depositTwo - depositOne, poolBConfigs.loanDuration, _7p, ONE),
            1
        );
        positionValue = bulletB.getPositionCurrentValue(positionFour);
        assertEq(positionValue, depositFour);

        uint256 timeAfterMaturity = 1 hours;
        skip(timeAfterMaturity);

        // Positions values after late repay threshold
        positionValue = bulletB.getPositionCurrentValue(positionOne);
        uint256 maturityExpectedPositionValue = depositOne +
            accrualsFor(depositOne, poolBConfigs.loanDuration, _5p, ONE);
        assertApproxEqAbs(
            positionValue,
            maturityExpectedPositionValue +
                accrualsFor(maturityExpectedPositionValue, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE),
            1
        );
        positionValue = bulletB.getPositionCurrentValue(positionTwo);
        maturityExpectedPositionValue = depositTwo + accrualsFor(depositTwo, poolBConfigs.loanDuration, _6p, ONE);
        assertApproxEqAbs(
            positionValue,
            maturityExpectedPositionValue +
                accrualsFor(maturityExpectedPositionValue, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE),
            1
        );
        positionValue = bulletB.getPositionCurrentValue(positionThree);
        uint256 maturityExpectedPositionValueBorrowed = borrowAmount -
            depositTwo -
            depositOne +
            accrualsFor(borrowAmount - depositTwo - depositOne, poolBConfigs.loanDuration, _7p, ONE);

        assertApproxEqAbs(
            positionValue,
            maturityExpectedPositionValueBorrowed +
                accrualsFor(
                    maturityExpectedPositionValueBorrowed,
                    timeAfterMaturity,
                    poolBConfigs.lateRepaymentFeeRate,
                    ONE
                ) +
                depositThree -
                (borrowAmount - depositTwo - depositOne),
            1
        );
        positionValue = bulletB.getPositionCurrentValue(positionFour);
        assertEq(positionValue, depositFour);
    }

    function testGetPositionCurrentValueAfterRepayAtMaturity(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount
    ) public {
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletA.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        uint256 positionFour = bulletA.deposit(_8p, depositFour, lenderFour);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        bulletA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletA.borrow(borrowAmount, borrower);

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        bulletA.repay();

        positionValue = bulletA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne + accrualsFor(depositOne, poolAConfigs.loanDuration, _5p, ONE), 5);
        positionValue = bulletA.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo + accrualsFor(depositTwo, poolAConfigs.loanDuration, _6p, ONE), 5);
        positionValue = bulletA.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree + accrualsFor(borrowAmount - depositTwo - depositOne, poolAConfigs.loanDuration, _7p, ONE),
            5
        );
        positionValue = bulletA.getPositionCurrentValue(positionFour);
        assertEq(positionValue, depositFour);
    }

    function testGetPositionCurrentValueAfterLateRepay(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount
    ) public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();

        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        uint256 positionFour = bulletB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);
        uint256 timeAfterMaturity = 1 hours;

        skip(poolBConfigs.loanDuration + timeAfterMaturity);

        // Repay
        vm.prank(borrower, borrower);
        bulletB.repay();

        positionValue = bulletB.getPositionCurrentValue(positionOne);
        uint256 maturityExpectedPositionValue = depositOne +
            accrualsFor(depositOne, poolBConfigs.loanDuration, _5p, ONE);
        assertApproxEqAbs(
            positionValue,
            maturityExpectedPositionValue +
                accrualsFor(maturityExpectedPositionValue, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE),
            5
        );
        positionValue = bulletB.getPositionCurrentValue(positionTwo);
        maturityExpectedPositionValue = depositTwo + accrualsFor(depositTwo, poolBConfigs.loanDuration, _6p, ONE);
        assertApproxEqAbs(
            positionValue,
            maturityExpectedPositionValue +
                accrualsFor(maturityExpectedPositionValue, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE),
            5
        );
        positionValue = bulletB.getPositionCurrentValue(positionThree);
        maturityExpectedPositionValue =
            borrowAmount -
            depositOne -
            depositTwo +
            accrualsFor(borrowAmount - depositOne - depositTwo, poolBConfigs.loanDuration, _7p, ONE);
        assertApproxEqAbs(
            positionValue,
            depositThree -
                (borrowAmount - depositOne - depositTwo) +
                maturityExpectedPositionValue +
                accrualsFor(maturityExpectedPositionValue, timeAfterMaturity, 0.1 ether, ONE),
            5
        );
        positionValue = bulletB.getPositionCurrentValue(positionFour);
        assertEq(positionValue, depositFour);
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
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletA.deposit(_7p, depositThree, lenderThree);

        positionValue = bulletA.getPositionCurrentValue(positionOne);
        assertEq(positionValue, depositOne);
        positionValue = bulletA.getPositionCurrentValue(positionTwo);
        assertEq(positionValue, depositTwo);
        positionValue = bulletA.getPositionCurrentValue(positionThree);
        assertEq(positionValue, depositThree);
    }

    function testGetPositionCurrentValuePartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        bulletA.withdraw(positionId, withdrawAmount);

        positionValue = bulletA.getPositionCurrentValue(positionId);
        assertEq(positionValue, depositAmount - withdrawAmount);
    }
}
