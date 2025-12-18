// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../libraries/TimeValue.sol';
import '../../../../libraries/FixedPointMathLib.sol';
import './../libraries/LoanTypes.sol';
import './../libraries/LoanLogic.sol';
import '../interfaces/ILoanBorrower.sol';
import './LoanState.sol';

/**
 * @title LoanBorrower
 * @author Atlendis Labs
 * @notice Implementation of the ILoanBorrower
 */
abstract contract LoanBorrower is LoanState, ILoanBorrower {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;
    using LoanLogic for LoanTypes.Tick;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 public borrowTimestamp;
    uint256 public totalBorrowedStatic;

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to borrower only
     */
    modifier onlyBorrower() {
        _onlyBorrower();
        _;
    }

    function _onlyBorrower() internal view {
        if (!rolesManager.isBorrower(msg.sender)) revert LoanErrors.LOAN_ONLY_BORROWER();
    }

    /*//////////////////////////////////////////////////////////////
                        VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoanBorrower
     */
    function getMaturity() external view returns (uint256 maturity) {
        if (poolPhase != LoanTypes.PoolPhase.ISSUED && poolPhase != LoanTypes.PoolPhase.NON_STANDARD) return 0;
        return borrowTimestamp + LOAN_DURATION;
    }

    /*//////////////////////////////////////////////////////////////
                        EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoanBorrower
     */
    function enableBookBuildingPhase() external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.INACTIVE) {
        poolPhase = LoanTypes.PoolPhase.BOOK_BUILDING;
        BOOK_BUILDING_PHASE_START_TIMESTAMP = block.timestamp;

        cancellationFeeEscrow = CANCELLATION_FEE_PC.mul(TARGET_ORIGINATION_AMOUNT);

        CUSTODIAN.deposit(cancellationFeeEscrow, msg.sender);

        emit BookBuildingPhaseEnabled(address(this), cancellationFeeEscrow);
    }

    /**
     * @inheritdoc ILoanBorrower
     */
    function withdrawRemainingEscrow(address to) external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.CANCELLED) {
        if (cancellationFeeEscrow == 0) revert LoanErrors.LOAN_NO_CANCELLATION_FEE_TO_WITHDRAW();

        uint256 toBeWithdrawn = cancellationFeeEscrow;
        cancellationFeeEscrow = 0;

        CUSTODIAN.withdraw(toBeWithdrawn, to);

        emit EscrowWithdrawn(address(this), toBeWithdrawn);
    }

    /**
     * @inheritdoc ILoanBorrower
     */
    function borrow(
        uint256 borrowedAmount,
        address to
    ) external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.ORIGINATION) {
        // Validation
        if (block.timestamp > ORIGINATION_PHASE_START_TIMESTAMP + ORIGINATION_PERIOD_DURATION)
            revert LoanErrors.LOAN_ORIGINATION_PHASE_EXPIRED();
        if (deposits == 0) revert LoanErrors.LOAN_NO_LIQUIDITY();

        if (deposits < MIN_ORIGINATION_AMOUNT) {
            borrowedAmount = deposits;
        } else if ((borrowedAmount < MIN_ORIGINATION_AMOUNT) || (borrowedAmount > TARGET_ORIGINATION_AMOUNT)) {
            revert LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE();
        } else if (borrowedAmount > deposits) {
            revert LoanErrors.LOAN_BORROW_AMOUNT_TOO_HIGH();
        }

        // Iteration on the ticks to form the loan
        bool borrowComplete = false;
        uint256 currentInterestRate = MIN_RATE;
        uint256 remainingAmount = borrowedAmount;
        while (remainingAmount > 0 && !borrowComplete && currentInterestRate <= MAX_RATE) {
            LoanTypes.Tick storage tick = ticks[currentInterestRate];
            if (tick.depositedAmount > 0) {
                uint256 amountToBorrow = remainingAmount;
                if (tick.depositedAmount < remainingAmount) amountToBorrow = tick.depositedAmount;

                (borrowComplete, remainingAmount) = tick.borrowFromTick(remainingAmount);
                (uint256 paymentAmount, uint256 earningsAmount) = getPaymentAmountForTick(
                    tick,
                    currentInterestRate,
                    PAYMENT_PERIOD,
                    totalPaymentsCount
                );
                tick.registerPaymentsAmounts(paymentAmount, earningsAmount);
                emit TickBorrowed(currentInterestRate, amountToBorrow, remainingAmount, paymentAmount, earningsAmount);
            }
            currentInterestRate += RATE_SPACING;
        }
        if (remainingAmount > 0) {
            revert LoanErrors.LOAN_NOT_ENOUGH_FUNDS_AVAILABLE();
        }

        // Update globals
        poolPhase = LoanTypes.PoolPhase.ISSUED;
        borrowTimestamp = block.timestamp;
        totalBorrowedStatic = borrowedAmount;

        // Fee calculation and transfers
        uint256 fees = FEES_CONTROLLER.registerBorrowingFees(borrowedAmount);
        FundsTransfer.chargedWithdraw({
            token: TOKEN,
            custodian: CUSTODIAN,
            recipient: to,
            amount: borrowedAmount + cancellationFeeEscrow - fees,
            fees: fees
        });

        emit Borrowed(msg.sender, borrowedAmount, fees, cancellationFeeEscrow);
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the amount of a single payment, as well at its earnings
     * @param tick Target tick
     * @param rate Rate of the tick
     * @param paymentPeriod Period of time during two payments
     * @param totalPaymentsCount Total number of payments for the loan
     * @return paymentAmount Amount of a single coupon payment
     * @return earnings Part of earnings of the payment
     */
    function getPaymentAmountForTick(
        LoanTypes.Tick memory tick,
        uint256 rate,
        uint256 paymentPeriod,
        uint256 totalPaymentsCount
    ) internal view virtual returns (uint256 paymentAmount, uint256 earnings);

    /**
     * @notice Get the number of payments due but not paid yet
     * @return numberOfPaymentsDue Number of payments
     */
    function _getNumberOfPaymentsExpired() internal view returns (uint256 numberOfPaymentsDue) {
        uint256 referenceTimestamp = timelock.executedAt > 0 ? timelock.executedAt : block.timestamp;
        numberOfPaymentsDue = LoanLogic.getNumberOfPaymentsExpired(
            referenceTimestamp,
            borrowTimestamp,
            LOAN_DURATION,
            REPAYMENT_PERIOD_DURATION,
            PAYMENT_PERIOD
        );
    }

    /**
     * @notice Make the payments that are due but not paid yet
     * @param finalPayment True if this is the final payment
     */
    function _makePaymentsDue(bool finalPayment) internal {
        uint256 paymentsToMake = _getNumberOfPaymentsExpired() - paymentsDoneCount;
        if (paymentsToMake == 0) revert LoanErrors.LOAN_NO_PAYMENTS_DUE();

        if (finalPayment) {
            if (totalPaymentsCount != paymentsDoneCount + paymentsToMake) revert LoanErrors.LOAN_ONLY_FINAL_PAYMENT();
        } else {
            if (totalPaymentsCount == paymentsDoneCount + paymentsToMake) revert LoanErrors.LOAN_NO_FINAL_PAYMENT();
        }

        uint256 totalPaymentAmount;
        uint256 totalEarnings;
        uint256 currentInterestRate = MIN_RATE;
        while (currentInterestRate <= MAX_RATE) {
            LoanTypes.Tick storage tick = ticks[currentInterestRate];
            if (tick.borrowedAmount > 0) {
                totalPaymentAmount += tick.singlePaymentAmount * paymentsToMake;
                totalEarnings += tick.singlePaymentEarnings * paymentsToMake;
            }
            currentInterestRate += RATE_SPACING;
        }
        paymentsDoneCount += paymentsToMake;

        uint256 fees = FEES_CONTROLLER.registerInterestFees(totalEarnings);
        FundsTransfer.chargedDepositToCustodian({
            token: TOKEN,
            custodian: CUSTODIAN,
            amount: totalPaymentAmount - fees,
            fees: fees
        });

        emit PaymentMade(msg.sender, paymentsDoneCount, totalPaymentAmount, fees);
    }

    function calculateRepayAmount(
        uint256 borrowedAmount,
        uint256 rate,
        uint256 timeDeltaIntoLateRepay,
        uint256 lateRepaymentRate
    ) internal virtual returns (uint256 amountToRepayForTick, uint256 tickFees);

    /**
     * @notice Repay the current loan
     */
    function _repay() internal onlyInPhase(LoanTypes.PoolPhase.ISSUED) {
        if (block.timestamp < borrowTimestamp + LOAN_DURATION - REPAYMENT_PERIOD_DURATION && !earlyRepayEnabled)
            revert LoanErrors.LOAN_REPAY_TOO_EARLY();

        uint256 timeDeltaIntoLateRepay = getLateRepayTimeDelta();
        uint256 repaidAmount = 0;
        uint256 fees = 0;
        uint256 currentInterestRate = MIN_RATE;
        while (currentInterestRate <= MAX_RATE) {
            LoanTypes.Tick storage tick = ticks[currentInterestRate];
            if (tick.borrowedAmount > 0) {
                (uint256 amountRepayForTick, uint256 tickFees) = calculateRepayAmount(
                    tick.borrowedAmount,
                    currentInterestRate,
                    timeDeltaIntoLateRepay,
                    LATE_REPAYMENT_FEE_RATE
                );
                tick.repaidAmount = amountRepayForTick - tickFees;
                fees += tickFees;
                repaidAmount += amountRepayForTick;

                emit TickRepaid(currentInterestRate, tick.repaidAmount, tickFees);
            }
            currentInterestRate += RATE_SPACING;
        }
        poolPhase = LoanTypes.PoolPhase.REPAID;

        FundsTransfer.chargedDepositToCustodian({
            token: TOKEN,
            custodian: CUSTODIAN,
            amount: repaidAmount - fees,
            fees: fees
        });

        emit PrincipalRepaid(msg.sender, repaidAmount, fees);
    }

    /**
     * @notice Gets the amount of time elapsed since maturity in case of late repayment
     * @return timeDeltaIntoLateRepay Amount of time since maturity
     */
    function getLateRepayTimeDelta() internal view returns (uint256 timeDeltaIntoLateRepay) {
        uint256 lateRepaymentThreshold = borrowTimestamp + LOAN_DURATION;
        timeDeltaIntoLateRepay = (block.timestamp > lateRepaymentThreshold)
            ? block.timestamp - lateRepaymentThreshold
            : 0;
    }
}
