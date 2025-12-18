// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract BulletGetCurrentAccrualsTest is BulletDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'BulletGetCurrentAccrualsTest contract');
    }

    function testGetCurrentAccrualsMultiplePositionsFullFillPartialFillZeroFillManyStagesInLoanCycle(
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
        assertApproxEqAbs(bulletB.getCurrentAccruals(), 0, 0);

        vm.prank(borrower, borrower);
        bulletB.enableBookBuildingPhase();
        timeSkipped = bound(timeSkipped, paymentPeriod, poolBConfigs.loanDuration - 1);
        timeAfterMaturity = bound(timeAfterMaturity, 0, poolBConfigs.loanDuration);
        depositOne = bound(depositOne, ONE, targetOriginationAmount / 3);
        depositTwo = bound(depositTwo, ONE, targetOriginationAmount / 3);
        depositThree = bound(depositThree, ONE, targetOriginationAmount / 3);
        depositFour = bound(depositFour, ONE, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, depositOne + depositTwo, depositOne + depositTwo + depositThree);
        vm.prank(lenderOne, lenderOne);
        bulletB.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        bulletB.deposit(_6p, depositTwo, lenderTwo);

        vm.prank(lenderThree, lenderThree);
        bulletB.deposit(_7p, depositThree, lenderThree);

        vm.prank(lenderFour, lenderFour);
        bulletB.deposit(_8p, depositFour, lenderFour);

        assertApproxEqAbs(bulletB.getCurrentAccruals(), 0, 0);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        bulletB.enableOriginationPhase();
        assertApproxEqAbs(bulletB.getCurrentAccruals(), 0, 0);

        // Borrow
        vm.prank(borrower, borrower);
        bulletB.borrow(borrowAmount, borrower);

        assertApproxEqAbs(bulletB.getCurrentAccruals(), 0, 0);

        skip(timeSkipped);

        uint256 currentAccruals = accrualsFor(depositOne, timeSkipped, _5p, ONE) +
            accrualsFor(depositTwo, timeSkipped, _6p, ONE) +
            accrualsFor(borrowAmount - depositOne - depositTwo, timeSkipped, _7p, ONE);

        assertApproxEqAbs(bulletB.getCurrentAccruals(), currentAccruals, 5);

        skip(poolBConfigs.loanDuration - timeSkipped);

        currentAccruals =
            accrualsFor(depositOne, poolBConfigs.loanDuration, _5p, ONE) +
            accrualsFor(depositTwo, poolBConfigs.loanDuration, _6p, ONE) +
            accrualsFor(borrowAmount - depositOne - depositTwo, poolBConfigs.loanDuration, _7p, ONE);

        assertApproxEqAbs(bulletB.getCurrentAccruals(), currentAccruals, 5);

        skip(timeAfterMaturity);

        currentAccruals =
            currentAccruals +
            accrualsFor(depositOne, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE) +
            accrualsFor(depositTwo, timeAfterMaturity, poolBConfigs.lateRepaymentFeeRate, ONE) +
            accrualsFor(
                borrowAmount - depositOne - depositTwo,
                timeAfterMaturity,
                poolBConfigs.lateRepaymentFeeRate,
                ONE
            );

        assertApproxEqAbs(bulletB.getCurrentAccruals(), currentAccruals, 5);

        vm.prank(borrower, borrower);
        bulletB.repay();
        assertApproxEqAbs(bulletB.getCurrentAccruals(), 0, 0);
    }
}
