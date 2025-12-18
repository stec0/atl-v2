// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract InstallmentLoanGetCurrentAccrualTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;
    uint256 installmentPaymentTickOne;
    uint256 earningTickOne;
    uint256 installmentPaymentTickTwo;
    uint256 earningTickTwo;
    uint256 installmentPaymentTickThree;
    uint256 earningTickThree;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanGetCurrentAccrualTest contract');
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
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        assertApproxEqAbs(installmentLoanB.getCurrentAccruals(), 0, 0);

        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();
        assertApproxEqAbs(installmentLoanB.getCurrentAccruals(), 0, 0);

        timeSkipped = bound(timeSkipped, paymentPeriod, poolBConfigs.loanDuration / 3);
        timeAfterMaturity = bound(timeAfterMaturity, 1, paymentPeriod);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo + ONE, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        installmentLoanB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        installmentLoanB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        installmentLoanB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        installmentLoanB.deposit(_8p, depositFour, lenderFour);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        assertApproxEqAbs(installmentLoanB.getCurrentAccruals(), 0, 0);

        // Borrow
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);

        assertApproxEqAbs(installmentLoanB.getCurrentAccruals(), 0, 0);

        skip(timeSkipped);
        uint256 totalPaymentCount = poolBConfigs.loanDuration / paymentPeriod;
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

        assertApproxEqAbs(
            installmentLoanB.getCurrentAccruals(),
            (timeSkipped / paymentPeriod) *
                (earningTickOne + earningTickTwo + earningTickThree) +
                ((timeSkipped - (timeSkipped / paymentPeriod) * paymentPeriod) *
                    (earningTickOne + earningTickTwo + earningTickThree)) /
                paymentPeriod,
            5
        );

        skip(timeSkipped);

        assertApproxEqAbs(
            installmentLoanB.getCurrentAccruals(),
            (((2 * timeSkipped) / paymentPeriod)) *
                (earningTickOne + earningTickTwo + earningTickThree) +
                ((2 * timeSkipped - ((2 * timeSkipped) / paymentPeriod) * paymentPeriod) *
                    (earningTickOne + earningTickTwo + earningTickThree)) /
                paymentPeriod,
            5
        );

        skip(poolBConfigs.loanDuration - 2 * timeSkipped);

        assertApproxEqAbs(
            installmentLoanB.getCurrentAccruals(),
            totalPaymentCount * (earningTickOne + earningTickTwo + earningTickThree),
            5
        );

        skip(timeAfterMaturity);

        assertApproxEqAbs(
            installmentLoanB.getCurrentAccruals(),
            totalPaymentCount *
                (earningTickOne + earningTickTwo + earningTickThree) +
                (borrowAmount * timeAfterMaturity).mul(poolBConfigs.lateRepaymentFeeRate).div(SECONDS_PER_YEAR * ONE),
            5
        );

        vm.prank(borrower, borrower);
        installmentLoanB.repay();
        assertApproxEqAbs(installmentLoanB.getCurrentAccruals(), 0, 0);
    }
}
