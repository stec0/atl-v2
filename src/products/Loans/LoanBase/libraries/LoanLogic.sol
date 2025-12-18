// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../libraries/FixedPointMathLib.sol';
import './LoanErrors.sol';
import './LoanTypes.sol';

/**
 * @title LoanLogic
 * @author Atlendis Labs
 */
library LoanLogic {
    using FixedPointMathLib for uint256;

    /**
     * @notice Gets the number of payments that are due and not yet paid
     * @param referenceTimestamp Either non standard procedure start or block timestamp
     * @param borrowTimestamp Borrow timestamp
     * @param loanDuration Duration of the loan
     * @param repaymentPeriodDuration Period of time before maturity when the borrower can repay
     * @param paymentPeriod Period of time during two payments
     * @return paymentsDueCount Total number of payments due
     */
    function getNumberOfPaymentsExpired(
        uint256 referenceTimestamp,
        uint256 borrowTimestamp,
        uint256 loanDuration,
        uint256 repaymentPeriodDuration,
        uint256 paymentPeriod
    ) internal pure returns (uint256 paymentsDueCount) {
        uint256 loanMaturity = borrowTimestamp + loanDuration;
        if (referenceTimestamp >= loanMaturity - repaymentPeriodDuration) return loanDuration / paymentPeriod;
        uint256 maturityCappedTimestamp = referenceTimestamp > loanMaturity ? loanMaturity : referenceTimestamp;
        return (maturityCappedTimestamp - borrowTimestamp) / paymentPeriod;
    }

    /**
     * @notice Gets the payment rate of a single payment
     * @param rate Rate of the loan
     * @param paymentPeriod Period of time during two payments
     * @param one Precision
     * @return paymentRate Actual rate of a payment
     */
    function getPaymentRate(
        uint256 rate,
        uint256 paymentPeriod,
        uint256 one
    ) internal pure returns (uint256 paymentRate) {
        paymentRate = (rate * one * paymentPeriod) / 365 days / one;
    }

    /**
     * @notice Distributes escrowed cancellation fee to tick
     * @param tick Target tick
     * @param cancellationFeePercentage Percentage of the total borrowed amount to be kept in escrow
     * @param remainingEscrow Remaining amount in escrow
     * @param redistributeCancelFee Distribution of cancellation fee to LP activation
     * @return cancelFeeForTick Cancel fee amount to be paid for a given tick
     */
    function repayCancelFeeForTick(
        LoanTypes.Tick storage tick,
        uint256 cancellationFeePercentage,
        uint256 remainingEscrow,
        bool redistributeCancelFee
    ) internal returns (uint256 cancelFeeForTick) {
        if (redistributeCancelFee) {
            if (cancellationFeePercentage.mul(tick.depositedAmount) > remainingEscrow) {
                cancelFeeForTick = remainingEscrow;
            } else {
                cancelFeeForTick = cancellationFeePercentage.mul(tick.depositedAmount);
            }
        }
        tick.repaidAmount = tick.depositedAmount + cancelFeeForTick;
    }

    /**
     * @notice Deposits amount to tick
     * @param tick Target tick
     * @param amount Amount to be deposited
     */
    function depositToTick(LoanTypes.Tick storage tick, uint256 amount) internal {
        tick.depositedAmount += amount;
    }

    /**
     * @notice Transfer an amount from one tick to another
     * @param currentTick Tick for which the deposited amount will decrease
     * @param newTick Tick for which the deposited amount will increase
     * @param amount The transferred amount
     */
    function updateTicksDeposit(
        LoanTypes.Tick storage currentTick,
        LoanTypes.Tick storage newTick,
        uint256 amount
    ) internal {
        currentTick.depositedAmount -= amount;
        newTick.depositedAmount += amount;
    }

    /**
     * @notice Register borrowed amount in tick
     * @param tick Target tick
     * @param amountToBorrow The amount to borrow
     * @return borrowComplete True if the deposited amount of the tick is larger than the amount to borrow
     * @return remainingAmount Remaining amount to borrow
     */
    function borrowFromTick(
        LoanTypes.Tick storage tick,
        uint256 amountToBorrow
    ) internal returns (bool borrowComplete, uint256 remainingAmount) {
        if (tick.depositedAmount == 0) return (false, amountToBorrow);

        if (tick.depositedAmount < amountToBorrow) {
            amountToBorrow -= tick.depositedAmount;
            tick.borrowedAmount += tick.depositedAmount;
            return (false, amountToBorrow);
        }

        if (tick.depositedAmount >= amountToBorrow) {
            tick.borrowedAmount += amountToBorrow;
            return (true, 0);
        }
    }

    /**
     * @notice Register amounts for a single payment in the target tick
     * @param tick Target tick
     * @param paymentAmount Total amount paid for a single payment
     * @param earningsAmount Earnings part of the payment made
     */
    function registerPaymentsAmounts(
        LoanTypes.Tick storage tick,
        uint256 paymentAmount,
        uint256 earningsAmount
    ) internal {
        tick.singlePaymentAmount = paymentAmount;
        tick.singlePaymentEarnings = earningsAmount;
    }

    /**
     * @notice Derive the allowed payments amount to be withdrawn
     * @param tick Target tick
     * @param position Position conducting the withdrawal
     * @param paymentsDoneCount Amount of payments that have been made
     * @return totalWithdrawablePayments Full amount of payments made that is withdrawable
     * @return earningsSubjectToFees The portion of the withdrawable payments made that represents interest rate paid
     */
    function getWithdrawablePayments(
        LoanTypes.Tick storage tick,
        LoanTypes.Position storage position,
        uint256 paymentsDoneCount
    ) internal view returns (uint256 totalWithdrawablePayments, uint256 earningsSubjectToFees) {
        uint256 paymentsAvailableToWithdraw = paymentsDoneCount - position.numberOfPaymentsWithdrawn;
        if (paymentsAvailableToWithdraw > 0) {
            totalWithdrawablePayments = (paymentsAvailableToWithdraw * position.depositedAmount)
                .mul(tick.singlePaymentAmount)
                .div(tick.depositedAmount);
            earningsSubjectToFees = (paymentsAvailableToWithdraw * position.depositedAmount)
                .mul(tick.singlePaymentEarnings)
                .div(tick.depositedAmount);
        }
    }

    /**
     * @notice Get the position repartition without payments
     * @param tick Target tick
     * @param poolPhase Current pool phase
     * @param depositedAmount Amount deposited in the position
     * @param hasPartiallyWithdrawn Determines if a withdrawal of unborrowed amounts already occured
     * @return withdrawable Amount that is available to withdraw
     * @return borrowedAmount Amount that is currently borrowed
     */
    function getPositionRepartition(
        LoanTypes.Tick storage tick,
        LoanTypes.PoolPhase poolPhase,
        uint256 depositedAmount,
        bool hasPartiallyWithdrawn
    ) internal view returns (uint256, uint256) {
        uint256 borrowedAmount;
        uint256 withdrawable;
        if (poolPhase == LoanTypes.PoolPhase.BOOK_BUILDING) {
            withdrawable = getPositionRepartitionBookBuildingPhase(depositedAmount);
        }
        if (poolPhase == LoanTypes.PoolPhase.ISSUED) {
            (withdrawable, borrowedAmount) = getPositionRepartitionNonStandardPhaseOrIssuedPhase(
                tick,
                depositedAmount,
                hasPartiallyWithdrawn
            );
        }
        if (poolPhase == LoanTypes.PoolPhase.CANCELLED) {
            withdrawable = getPositionRepartitionCancelledPhase(tick, depositedAmount);
        }
        if (poolPhase == LoanTypes.PoolPhase.REPAID) {
            withdrawable = getPositionRepartitionRepaidPhase(tick, depositedAmount, hasPartiallyWithdrawn);
        }

        if (poolPhase == LoanTypes.PoolPhase.NON_STANDARD) {
            (withdrawable, borrowedAmount) = getPositionRepartitionNonStandardPhaseOrIssuedPhase(
                tick,
                depositedAmount,
                hasPartiallyWithdrawn
            );
        }
        return (withdrawable, borrowedAmount);
    }

    /**
     * @notice Gets the position reparition during the book building phase
     * @param depositedAmount Amount that was deposited in the position
     * @return withdrawable Amount that is available to withdraw
     */
    function getPositionRepartitionBookBuildingPhase(
        uint256 depositedAmount
    ) internal pure returns (uint256 withdrawable) {
        withdrawable = depositedAmount;
    }

    /**
     * @notice Gets the position reparition during the cancelled phase
     * @param tick Target tick
     * @param depositedAmount Amount deposited in the position
     * @return withdrawable Amount that is available to withdraw
     */
    function getPositionRepartitionCancelledPhase(
        LoanTypes.Tick storage tick,
        uint256 depositedAmount
    ) internal view returns (uint256 withdrawable) {
        withdrawable = depositedAmount.mul(tick.repaidAmount).div(tick.depositedAmount);
    }

    /**
     * @notice Gets the position reparition during the issued and non standard phase
     * @param tick Target tick
     * @param depositedAmount Amount deposited in the position
     * @param hasPartiallyWithdrawn Determines if a withdrawal of unborrowed amounts already occured
     * @return withdrawable Amount that is available to withdraw
     * @return borrowedAmount Amount that is currently borrowed
     */
    function getPositionRepartitionNonStandardPhaseOrIssuedPhase(
        LoanTypes.Tick storage tick,
        uint256 depositedAmount,
        bool hasPartiallyWithdrawn
    ) internal view returns (uint256 withdrawable, uint256 borrowedAmount) {
        if (tick.borrowedAmount == 0) {
            withdrawable = depositedAmount;
        }

        // partially matched tick
        if (tick.borrowedAmount > 0 && tick.borrowedAmount < tick.depositedAmount) {
            uint256 notMatched = depositedAmount.mul(tick.depositedAmount - tick.borrowedAmount).div(
                tick.depositedAmount
            );
            withdrawable = hasPartiallyWithdrawn ? 0 : notMatched;
            borrowedAmount = depositedAmount - notMatched;
        }
        // fully matched tick
        if (tick.depositedAmount == tick.borrowedAmount) {
            borrowedAmount = depositedAmount;
        }
    }

    /**
     * @notice Gets the position reparition during the repaid phase
     * @param tick Target tick
     * @param depositedAmount Amount deposited in the position
     * @param hasPartiallyWithdrawn Determines if a withdrawal of unborrowed amounts already occured
     * @return withdrawable Amount that is available to withdraw
     */
    function getPositionRepartitionRepaidPhase(
        LoanTypes.Tick storage tick,
        uint256 depositedAmount,
        bool hasPartiallyWithdrawn
    ) internal view returns (uint256 withdrawable) {
        if (tick.borrowedAmount == 0) {
            withdrawable = depositedAmount;
        }
        if (tick.borrowedAmount > 0) {
            withdrawable = depositedAmount.mul(tick.repaidAmount).div(tick.depositedAmount);
            if (!hasPartiallyWithdrawn) {
                withdrawable += depositedAmount.mul(tick.depositedAmount - tick.borrowedAmount).div(
                    tick.depositedAmount
                );
            }
        }
    }

    /**
     * @notice Getter to retrieve the current available amount to withdraw (payments made and unborrowed amounts) and the borrowed amount
     * @param tick Target tick
     * @param position Relevant position
     * @param poolPhase Current pool phase of the pool
     * @param paymentsDoneCount Amount of payments that have been made
     */
    function getPayableLoanPositionRepartition(
        LoanTypes.Tick storage tick,
        LoanTypes.Position storage position,
        LoanTypes.PoolPhase poolPhase,
        uint256 paymentsDoneCount
    ) internal view returns (uint256 withdrawable, uint256 borrowedAmount) {
        (withdrawable, borrowedAmount) = getPositionRepartition(
            tick,
            poolPhase,
            position.depositedAmount,
            position.hasPartiallyWithdrawn
        );

        uint256 paymentsAvailableToWithdraw = paymentsDoneCount - position.numberOfPaymentsWithdrawn;
        withdrawable += position.depositedAmount.mul(paymentsAvailableToWithdraw * tick.singlePaymentAmount).div(
            tick.depositedAmount
        );

        ///@dev earnings and payment are not equal for installment loans. In case of installment loans we deduct principal from borrowed amount
        if (tick.singlePaymentAmount != tick.singlePaymentEarnings && poolPhase != LoanTypes.PoolPhase.REPAID) {
            borrowedAmount -= position
                .depositedAmount
                .mul((tick.singlePaymentAmount - tick.singlePaymentEarnings) * paymentsDoneCount)
                .div(tick.depositedAmount);
        }
    }
}
