// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';
import 'src/products/Loans/LoanBase/LoanBase.sol';
import 'src/products/Loans/LoanBase/libraries/LoanTypes.sol';
import './Helpers.sol';

abstract contract LoanAssertions is Test, Helpers {
    using FixedPointMathLib for uint256;

    ///@dev make use of state to avoid stack too deep
    uint256 positionId;
    address instanceAddress;
    uint256 actualPositionDepositedAmount;
    uint256 actualPositionRate;
    uint256 actualPositionDepositBlockNumber;
    bool actualPositionHasPartiallyWithdrawn;
    uint256 actualPositionNumberOfPaymentsWithdrawn;
    bool actualHasPartiallyWithdrawn;

    function assertPositionState(
        uint256 expectedDepositedAmount,
        uint256 expectedRate,
        uint256 expectedDepositBlockNumber,
        bool expectedHasPartiallyWithdrawn,
        uint256 expectedNumberOfPaymentsWithdrawn,
        uint256 expectedCurrentValue,
        uint256 expectedRepartitionBorrowedAmount,
        uint256 expectedRepartitionWithdrawable,
        bool positionExists
    ) internal {
        if (positionExists) {
            (uint256 withdrawable, uint256 borrowedAmount) = LoanBase(instanceAddress).getPositionRepartition(
                positionId
            );

            assertApproxEqAbs(borrowedAmount, expectedRepartitionBorrowedAmount, 70, 'position borrowedAmount');
            assertApproxEqAbs(withdrawable, expectedRepartitionWithdrawable, 70, 'position withdrawable');
            assertApproxEqAbs(
                LoanBase(instanceAddress).getPositionCurrentValue(positionId),
                expectedCurrentValue,
                100,
                'position value'
            );
        }

        (
            actualPositionDepositedAmount,
            actualPositionRate,
            actualPositionDepositBlockNumber,
            actualPositionHasPartiallyWithdrawn,
            actualPositionNumberOfPaymentsWithdrawn
        ) = LoanBase(instanceAddress).positions(positionId);

        assertApproxEqAbs(actualPositionDepositedAmount, expectedDepositedAmount, 5, 'position depositedAmount');
        assertApproxEqAbs(actualPositionRate, expectedRate, 5, 'position rate');
        assertApproxEqAbs(
            actualPositionDepositBlockNumber,
            expectedDepositBlockNumber,
            5,
            'position depositBlockNumber'
        );
        assertApproxEqAbs(
            actualPositionNumberOfPaymentsWithdrawn,
            expectedNumberOfPaymentsWithdrawn,
            5,
            'numberOfPaymentsWithdrawn'
        );
        assertEq(actualPositionHasPartiallyWithdrawn, expectedHasPartiallyWithdrawn, ' position hasPartiallyWithdrawn');
    }

    function assertGlobals(
        LoanTypes.PoolPhase expectedPoolPhase,
        uint256 expectedDeposits,
        uint256 expectedTotalPaymentsCount,
        uint256 expectedTotalBorrowed,
        uint256 expectedAccruals
    ) internal {
        assertEq(uint256(LoanBase(instanceAddress).poolPhase()), uint256(expectedPoolPhase), 'poolPhase');
        assertApproxEqAbs(expectedDeposits, LoanBase(instanceAddress).deposits(), 5, 'deposits');
        assertEq(LoanBase(instanceAddress).totalPaymentsCount(), expectedTotalPaymentsCount, 'totalPaymentsCount');
        assertApproxEqAbs(LoanBase(instanceAddress).totalBorrowed(), expectedTotalBorrowed, 50, 'totalBorrowed');
        assertApproxEqAbs(LoanBase(instanceAddress).getCurrentAccruals(), expectedAccruals, 5, 'expectedAccruals');
    }

    function assertTickState(
        uint256 rate,
        uint256 expectedDepositedAmount,
        uint256 expectedBorrowedAmount,
        uint256 expectedRepaidAmount,
        uint256 expectedSinglePaymentAmount,
        uint256 expectedSinglePaymentEarnings
    ) internal {
        (
            uint256 depositedAmount,
            uint256 borrowedAmount,
            uint256 repaidAmount,
            uint256 singlePaymentAmount,
            uint256 singlePaymentEarnings
        ) = LoanBase(instanceAddress).ticks(rate);

        assertEq(depositedAmount, expectedDepositedAmount, 'tick depositedAmount');
        assertEq(borrowedAmount, expectedBorrowedAmount, 'tick borrowedAmount');
        assertApproxEqAbs(repaidAmount, expectedRepaidAmount, 5, 'tick repaidAmount');
        assertApproxEqAbs(singlePaymentAmount, expectedSinglePaymentAmount, 5, 'tick singlePaymentAmount');
        assertApproxEqAbs(singlePaymentEarnings, expectedSinglePaymentEarnings, 5, 'tick singlePaymentEarnings');
    }
}
