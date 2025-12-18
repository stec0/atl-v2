// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../interfaces/IPool.sol';
import './interfaces/ILoan.sol';
import './modules/LoanGovernance.sol';
import './modules/LoanLender.sol';
import './modules/LoanBorrower.sol';

/**
 * @title LoanBase
 * @author Atlendis Labs
 * @notice Base contract for all Loans products
 */
abstract contract LoanBase is ILoan, LoanState, LoanGovernance, LoanLender, LoanBorrower {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using FixedPointMathLib for uint256;
    using LoanLogic for LoanTypes.Tick;

    /*//////////////////////////////////////////////////////////////
                        PUBLIC VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoan
     */
    function getPosition(
        uint256 positionId
    ) public view returns (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) {
        LoanTypes.Position memory position = positions[positionId];
        LoanTypes.Tick storage tick = ticks[position.rate];
        /// @dev checks if position exists
        owner = ownerOf(positionId);
        depositedAmount = position.depositedAmount;
        rate = position.rate;
        if (poolPhase == LoanTypes.PoolPhase.BOOK_BUILDING) {
            status = PositionStatus.AVAILABLE;
        } else if (poolPhase == LoanTypes.PoolPhase.ISSUED) {
            if (tick.borrowedAmount == 0) {
                status = PositionStatus.UNAVAILABLE;
            } else {
                status = PositionStatus.BORROWED;
            }
        } else {
            status = PositionStatus.UNAVAILABLE;
        }
    }

    /**
     * @inheritdoc ILoan
     */
    function getPositionRepartition(
        uint256 positionId
    ) public view virtual returns (uint256 withdrawable, uint256 borrowedAmount);

    /**
     * @inheritdoc ILoan
     */
    function getPositionCurrentValue(uint256 positionId) external view virtual returns (uint256 positionCurrentValue);

    /**
     * @inheritdoc ILoan
     */
    function getCurrentAccruals() external view virtual returns (uint256 currentAccruals);

    function _getLateRepaymentAccruals(
        uint256 borrowedAmount,
        uint256 timeDeltaLateRepay
    ) internal view virtual returns (uint256 lateRepaymentAccruals);

    /**
     * @inheritdoc ILoan
     */
    function totalBorrowed() external view virtual returns (uint256 totalCurrentBorrowed) {
        return totalBorrowedStatic;
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the current loan accruals for a payments based loan
     * @return currentAccruals The total current accruals for the ongoing loan
     */
    function _getPaymentsLoanCurrentAccruals() internal view returns (uint256 currentAccruals) {
        if (poolPhase == LoanTypes.PoolPhase.NON_STANDARD || poolPhase == LoanTypes.PoolPhase.ISSUED) {
            uint256 referenceTimestamp = timelock.executedAt > 0 ? timelock.executedAt : block.timestamp;
            uint256 numberOfPaymentsExpired = _getNumberOfPaymentsExpired();
            uint256 paymentsDue = numberOfPaymentsExpired - paymentsDoneCount;
            uint256 timeIntoCurrentPayment = paymentsDoneCount == totalPaymentsCount ||
                numberOfPaymentsExpired == totalPaymentsCount
                ? 0
                : (referenceTimestamp - borrowTimestamp) - numberOfPaymentsExpired * PAYMENT_PERIOD;

            uint256 totalMissedEarnings;
            uint256 totalRunningEarnings;
            uint256 lateRepayEarnings;
            uint256 currentInterestRate = MIN_RATE;
            while (currentInterestRate <= MAX_RATE) {
                LoanTypes.Tick storage tick = ticks[currentInterestRate];
                if (tick.borrowedAmount > 0) {
                    uint256 earnings = tick.singlePaymentEarnings;
                    totalMissedEarnings += earnings * paymentsDue;
                    totalRunningEarnings += (earnings * timeIntoCurrentPayment * ONE) / PAYMENT_PERIOD / ONE;
                    if (referenceTimestamp > (borrowTimestamp + LOAN_DURATION)) {
                        lateRepayEarnings += _getLateRepaymentAccruals(
                            tick.borrowedAmount,
                            referenceTimestamp - (borrowTimestamp + LOAN_DURATION)
                        );
                    }
                }

                currentInterestRate += RATE_SPACING;
            }

            currentAccruals = totalMissedEarnings + totalRunningEarnings + lateRepayEarnings;
        }
    }

    /**
     * @notice Get the current position value for a payments based loan
     * @param positionId ID of the position to withdraw
     * @return positionCurrentValue Current value of the position
     */
    function _getPayableLoanPositionCurrentValue(
        uint256 positionId
    ) internal view returns (uint256 positionCurrentValue) {
        (uint256 withdrawable, uint256 borrowedAmount) = getPositionRepartition(positionId);

        uint256 referenceTimestamp = timelock.executedAt > 0 ? timelock.executedAt : block.timestamp;
        uint256 numberOfPaymentsExpired = _getNumberOfPaymentsExpired();
        uint256 timeIntoCurrentPayment = paymentsDoneCount == totalPaymentsCount ||
            numberOfPaymentsExpired == totalPaymentsCount
            ? 0
            : (referenceTimestamp - borrowTimestamp) - numberOfPaymentsExpired * PAYMENT_PERIOD;
        uint256 singlePaymentEarnings = positions[positionId]
            .depositedAmount
            .mul(ticks[positions[positionId].rate].singlePaymentEarnings)
            .div(ticks[positions[positionId].rate].depositedAmount);
        uint256 paymentsAmountDue = singlePaymentEarnings * (numberOfPaymentsExpired - paymentsDoneCount);
        uint256 runningPaymentsDue = (singlePaymentEarnings * timeIntoCurrentPayment * ONE) / PAYMENT_PERIOD / ONE;
        positionCurrentValue = withdrawable + borrowedAmount + paymentsAmountDue + runningPaymentsDue;
    }
}
