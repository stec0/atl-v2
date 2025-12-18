// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract BulletGetPositionRepartitionTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletGetPositionRepartitionTest contract');
    }

    function testGetPositionRepartitionMultiplePositionsFullFillPartialFillZeroFill(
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

        (uint256 withdrawable, uint256 borrowedAmount) = bulletA.getPositionRepartition(positionOne);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositOne, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositTwo, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionThree);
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

        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionFour);

        assertApproxEqAbs(withdrawable, depositFour, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, 0, 1, 'positionRepartion borrowedAmount');
    }

    function testGetPositionRepartitionAfterRepay(uint256 depositOne, uint256 depositTwo, uint256 borrowAmount) public {
        depositOne = bound(depositOne, minOriginationAmount, targetOriginationAmount / 2);
        depositTwo = bound(depositTwo, minOriginationAmount, targetOriginationAmount / 2);
        borrowAmount = bound(borrowAmount, depositOne, depositOne + depositTwo);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = bulletA.deposit(_6p, depositTwo, lenderOne);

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

        (uint256 withdrawable, uint256 borrowedAmount) = bulletA.getPositionRepartition(positionOne);
        assertApproxEqAbs(withdrawable, depositOne + accrualsFor(depositOne, poolAConfigs.loanDuration, _5p, ONE), 5);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(
            withdrawable,
            depositTwo + accrualsFor(borrowAmount - depositOne, poolAConfigs.loanDuration, _6p, ONE),
            5
        );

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
        uint256 positionOne = bulletA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = bulletA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = bulletA.deposit(_7p, depositThree, lenderThree);

        (uint256 withdrawable, uint256 borrowedAmount) = bulletA.getPositionRepartition(positionOne);
        assertEq(withdrawable, depositOne);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionTwo);
        assertEq(withdrawable, depositTwo);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = bulletA.getPositionRepartition(positionThree);
        assertEq(withdrawable, depositThree);
        assertEq(borrowedAmount, 0);
    }

    function testGetPositionRepartitionPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = bulletA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        bulletA.withdraw(positionId, withdrawAmount);

        (uint256 withdrawable, uint256 borrowedAmount) = bulletA.getPositionRepartition(positionId);
        assertEq(withdrawable, depositAmount - withdrawAmount);
        assertEq(borrowedAmount, 0);
    }
}
