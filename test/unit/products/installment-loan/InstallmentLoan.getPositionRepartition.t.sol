// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract InstallmentLoanGetPositionRepartitionTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    uint256 installmentPaymentTickOne;
    uint256 earningTickOne;
    uint256 installmentPaymentTickTwo;
    uint256 earningTickTwo;
    uint256 installmentPaymentTickThree;
    uint256 earningTickThree;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanGetPositionRepartitionTest contract');
    }

    function testGetPositionRepartitionMultiplePositionsFullFillPartialFillZeroFill(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount,
        uint256 installmentsToPay
    ) public {
        installmentsToPay = bound(installmentsToPay, 1, poolAConfigs.loanDuration / paymentPeriod - 1);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanA.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        uint256 positionFour = installmentLoanA.deposit(_8p, depositFour, lenderFour);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(borrowAmount, borrower);

        (uint256 withdrawable, uint256 borrowedAmount) = installmentLoanA.getPositionRepartition(positionOne);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositOne, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(withdrawable, 0, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, depositTwo, 1, 'positionRepartion borrowedAmount');
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionThree);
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

        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionFour);
        assertApproxEqAbs(withdrawable, depositFour, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, 0, 1, 'positionRepartion borrowedAmount');

        skip(installmentsToPay * paymentPeriod);

        (installmentPaymentTickOne, earningTickOne) = installmentPaymentFor(
            depositOne,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        (installmentPaymentTickTwo, earningTickTwo) = installmentPaymentFor(
            depositTwo,
            paymentPeriod,
            _6p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        (installmentPaymentTickThree, earningTickThree) = installmentPaymentFor(
            borrowAmount - depositOne - depositTwo,
            paymentPeriod,
            _7p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            installmentsToPay,
            installmentsToPay * (installmentPaymentTickOne + installmentPaymentTickTwo + installmentPaymentTickThree),
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionOne);
        assertApproxEqAbs(
            withdrawable,
            installmentsToPay * installmentPaymentTickOne,
            5,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(
            borrowedAmount,
            depositOne - (installmentPaymentTickOne - earningTickOne) * installmentsToPay,
            5,
            'positionRepartion borrowedAmount'
        );
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionTwo);
        assertApproxEqAbs(
            withdrawable,
            installmentsToPay * installmentPaymentTickTwo,
            5,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(
            borrowedAmount,
            depositTwo - (installmentPaymentTickTwo - earningTickTwo) * installmentsToPay,
            5,
            'positionRepartion borrowedAmount'
        );
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionThree);
        assertApproxEqAbs(
            withdrawable,
            depositThree - (borrowAmount - depositOne - depositTwo) + installmentsToPay * installmentPaymentTickThree,
            5,
            'positionRepartion withdrawable'
        );
        assertApproxEqAbs(
            borrowedAmount,
            borrowAmount -
                depositTwo -
                depositOne -
                (installmentPaymentTickThree - earningTickThree) *
                installmentsToPay,
            5,
            'positionRepartion borrowedAmount'
        );

        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionFour);
        assertApproxEqAbs(withdrawable, depositFour, 1, 'positionRepartion withdrawable');
        assertApproxEqAbs(borrowedAmount, 0, 1, 'positionRepartion borrowedAmount');
    }

    function testGetPositionRepartitionAfterRepay(uint256 depositOne) public {
        depositOne = bound(depositOne, minOriginationAmount, targetOriginationAmount - ONE);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = installmentLoanA.deposit(_6p, 10 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(depositOne, borrower);

        skip(poolAConfigs.loanDuration);

        // Repay
        vm.prank(borrower, borrower);
        installmentLoanA.repay();

        (installmentPaymentTickOne, earningTickOne) = installmentPaymentFor(
            depositOne,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        (uint256 withdrawable, uint256 borrowedAmount) = installmentLoanA.getPositionRepartition(positionOne);
        assertApproxEqAbs(
            withdrawable,
            (poolAConfigs.loanDuration / paymentPeriod) * installmentPaymentTickOne,
            1,
            'unborrowed position repartition'
        );
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionTwo);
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
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanA.deposit(_7p, depositThree, lenderThree);

        (uint256 withdrawable, uint256 borrowedAmount) = installmentLoanA.getPositionRepartition(positionOne);
        assertEq(withdrawable, depositOne);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionTwo);
        assertEq(withdrawable, depositTwo);
        assertEq(borrowedAmount, 0);
        (withdrawable, borrowedAmount) = installmentLoanA.getPositionRepartition(positionThree);
        assertEq(withdrawable, depositThree);
        assertEq(borrowedAmount, 0);
    }

    function testGetPositionRepartitionPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        installmentLoanA.withdraw(positionId, withdrawAmount);

        (uint256 withdrawable, uint256 borrowedAmount) = installmentLoanA.getPositionRepartition(positionId);
        assertEq(withdrawable, depositAmount - withdrawAmount);
        assertEq(borrowedAmount, 0);
    }
}
