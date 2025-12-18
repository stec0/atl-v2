// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract InstallmentLoanGetPositionCurrentValueTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    /// @dev use state variable to avoid stack too deep
    uint256 positionValue;
    uint256 installmentPaymentTickOne;
    uint256 earningTickOne;
    uint256 installmentPaymentTickTwo;
    uint256 earningTickTwo;
    uint256 installmentPaymentTickThree;
    uint256 earningTickThree;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanGetPositionCurrentValueTest contract');
    }

    function testGetPositionCurrentValueMultiplePositionsFullFillPartialFillZeroFill(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 depositFour,
        uint256 borrowAmount,
        uint256 installmentsToPay
    ) public {
        installmentsToPay = bound(installmentsToPay, 1, (poolBConfigs.loanDuration / 2) / paymentPeriod - 1);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo + ONE, depositOne + depositTwo + depositThree);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        installmentLoanB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);

        // Positions values right after borrow
        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositOne, 1);
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(positionValue, depositTwo, 1);
        positionValue = installmentLoanB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(positionValue, depositThree, 1);
        positionValue = installmentLoanB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);

        (installmentPaymentTickOne, earningTickOne) = installmentPaymentFor(
            depositOne,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );
        (installmentPaymentTickTwo, earningTickTwo) = installmentPaymentFor(
            depositTwo,
            paymentPeriod,
            _6p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );
        (installmentPaymentTickThree, earningTickThree) = installmentPaymentFor(
            borrowAmount - depositOne - depositTwo,
            paymentPeriod,
            _7p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );

        skip(installmentsToPay * paymentPeriod);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(
            borrower,
            installmentsToPay,
            installmentsToPay * (installmentPaymentTickOne + installmentPaymentTickTwo + installmentPaymentTickThree),
            0
        );
        vm.prank(borrower, borrower);
        installmentLoanB.makePaymentsDue();

        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne -
                installmentsToPay *
                (installmentPaymentTickOne - earningTickOne) +
                depositOne.mul(installmentsToPay * installmentPaymentTickOne).div(depositOne),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo -
                installmentsToPay *
                (installmentPaymentTickTwo - earningTickTwo) +
                depositTwo.mul(installmentsToPay * installmentPaymentTickTwo).div(depositTwo),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree -
                installmentsToPay *
                (installmentPaymentTickThree - earningTickThree) +
                depositThree.mul(installmentsToPay * installmentPaymentTickThree).div(depositThree),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);
        vm.prank(borrower, borrower);
        skip(installmentsToPay * paymentPeriod);

        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne -
                2 *
                installmentsToPay *
                (installmentPaymentTickOne - earningTickOne) +
                depositOne.mul(2 * installmentsToPay * installmentPaymentTickOne).div(depositOne),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo -
                2 *
                installmentsToPay *
                (installmentPaymentTickTwo - earningTickTwo) +
                depositTwo.mul(2 * installmentsToPay * installmentPaymentTickTwo).div(depositTwo),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree -
                2 *
                installmentsToPay *
                (installmentPaymentTickThree - earningTickThree) +
                depositThree.mul(2 * installmentsToPay * installmentPaymentTickThree).div(depositThree),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);
        vm.prank(borrower, borrower);
        installmentLoanB.makePaymentsDue();

        vm.roll(2);
        vm.prank(lenderOne, lenderOne);
        installmentLoanB.withdraw(positionOne);
        vm.prank(lenderTwo, lenderTwo);
        installmentLoanB.withdraw(positionTwo);
        vm.prank(lenderThree, lenderThree);
        installmentLoanB.withdraw(positionThree);

        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne - 2 * installmentsToPay * (installmentPaymentTickOne - earningTickOne),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo - 2 * installmentsToPay * (installmentPaymentTickTwo - earningTickTwo),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree -
                (depositOne + depositTwo + depositThree - borrowAmount) -
                2 *
                installmentsToPay *
                (installmentPaymentTickThree - earningTickThree),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(3);
        assertApproxEqAbs(positionValue, depositFour, 1);

        skip(poolBConfigs.loanDuration - 2 * installmentsToPay * paymentPeriod);
        vm.prank(borrower, borrower);
        installmentLoanB.repay();
        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositOne +
                depositOne
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * installmentsToPay) *
                            installmentPaymentTickOne
                    )
                    .div(depositOne) -
                (poolBConfigs.loanDuration / paymentPeriod) *
                (installmentPaymentTickOne - earningTickOne),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            depositTwo +
                depositTwo
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * installmentsToPay) *
                            installmentPaymentTickTwo
                    )
                    .div(depositTwo) -
                (poolBConfigs.loanDuration / paymentPeriod) *
                (installmentPaymentTickTwo - earningTickTwo),
            100
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionThree);
        assertApproxEqAbs(
            positionValue,
            depositThree +
                depositThree
                    .mul(
                        ((poolBConfigs.loanDuration / paymentPeriod) - 2 * installmentsToPay) *
                            installmentPaymentTickThree
                    )
                    .div(depositThree) -
                (poolBConfigs.loanDuration / paymentPeriod) *
                (installmentPaymentTickThree - earningTickThree) -
                (depositThree - (borrowAmount - depositOne - depositTwo)),
            100
        );
    }

    function testGetPositionCurrentValueAfterLateRepay(uint256 depositOne, uint256 depositTwo) public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        uint256 borrowAmount = depositOne + depositTwo;
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanB.deposit(_6p, depositTwo, lenderTwo);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);
        uint256 timeAfterMaturity = 1 hours;

        skip(poolBConfigs.loanDuration + timeAfterMaturity);

        // Repay
        vm.prank(borrower, borrower);
        installmentLoanB.repay();

        (installmentPaymentTickOne, earningTickOne) = installmentPaymentFor(
            depositOne,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );
        (installmentPaymentTickTwo, earningTickTwo) = installmentPaymentFor(
            depositTwo,
            paymentPeriod,
            _6p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );

        positionValue = installmentLoanB.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            (depositOne * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE) +
                depositOne.mul((poolBConfigs.loanDuration / paymentPeriod) * installmentPaymentTickOne).div(depositOne),
            1
        );
        positionValue = installmentLoanB.getPositionCurrentValue(positionTwo);
        assertApproxEqAbs(
            positionValue,
            (depositTwo * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE) +
                depositTwo.mul((poolBConfigs.loanDuration / paymentPeriod) * installmentPaymentTickTwo).div(depositTwo),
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
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanA.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanA.deposit(_7p, depositThree, lenderThree);

        positionValue = installmentLoanA.getPositionCurrentValue(positionOne);
        assertEq(positionValue, depositOne);
        positionValue = installmentLoanA.getPositionCurrentValue(positionTwo);
        assertEq(positionValue, depositTwo);
        positionValue = installmentLoanA.getPositionCurrentValue(positionThree);
        assertEq(positionValue, depositThree);
    }

    function testGetPositionCurrentValuePartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(lenderOne);
        uint256 positionId = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        vm.roll(block.number + 1);
        installmentLoanA.withdraw(positionId, withdrawAmount);

        positionValue = installmentLoanA.getPositionCurrentValue(positionId);
        assertEq(positionValue, depositAmount - withdrawAmount);
    }

    function testGetPositionCurrentValueDoesNotChangeAfterNonStandardProcedureInitiated(
        uint256 depositAmount,
        uint256 installmentsToPay,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minOriginationAmount * 2, targetOriginationAmount);
        installmentsToPay = bound(installmentsToPay, 1, (poolAConfigs.loanDuration / 2) / paymentPeriod);
        borrowAmount = bound(borrowAmount, depositAmount / 2, depositAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        positionValue = installmentLoanA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositAmount, 0);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        installmentLoanA.borrow(borrowAmount, borrower);

        (installmentPaymentTickOne, earningTickOne) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        skip(installmentsToPay * paymentPeriod);
        vm.expectEmit(true, true, false, true);
        emit PaymentMade(borrower, installmentsToPay, installmentsToPay * installmentPaymentTickOne, 0);
        vm.prank(borrower, borrower);
        installmentLoanA.makePaymentsDue();

        positionValue = installmentLoanA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(positionValue, depositAmount + installmentsToPay * earningTickOne, 2);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(installmentLoanA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        installmentLoanA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        installmentLoanA.executeTimelock();
        vm.stopPrank();

        uint256 timeIntoLoanDuration = installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY() +
            installmentsToPay *
            paymentPeriod;
        uint256 timeIntoCurrentPayment = timeIntoLoanDuration - (timeIntoLoanDuration / paymentPeriod) * paymentPeriod;

        positionValue = installmentLoanA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositAmount +
                installmentsToPay *
                earningTickOne +
                (installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY() / paymentPeriod) *
                earningTickOne +
                (earningTickOne * timeIntoCurrentPayment) /
                paymentPeriod,
            2
        );

        skip(2 * paymentPeriod);

        positionValue = installmentLoanA.getPositionCurrentValue(positionOne);
        assertApproxEqAbs(
            positionValue,
            depositAmount +
                installmentsToPay *
                earningTickOne +
                (installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY() / paymentPeriod) *
                earningTickOne +
                (earningTickOne * timeIntoCurrentPayment) /
                paymentPeriod,
            2
        );
    }
}
