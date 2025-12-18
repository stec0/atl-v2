// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../common/fees/interfaces/IFeesController.sol';
import '../../../libraries/FixedPointMathLib.sol';
import './AccrualsHelpers.sol';
import './Errors.sol';
import './DataTypes.sol';

/**
 * @title BorrowerLogic
 * @author Atlendis Labs
 */
library BorrowerLogic {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when amount in a tick has been borrowed
     * @param rate Rate of the tick
     * @param borrowedAmount Amount of funds borrowed against the tick
     */
    event TickBorrowed(uint256 rate, uint256 borrowedAmount);

    /**
     * @notice Emitted when amount in a tick has been repaid
     * @param rate Rate of the tick
     * @param availableAmount Amount of funds available in the tick
     */
    event TickRepaid(uint256 rate, uint256 availableAmount);

    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                CONSTANTS
    //////////////////////////////////////////////////////////////*/
    uint256 constant RAY = 1e27;

    /*//////////////////////////////////////////////////////////////
                            BORROW
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Borrow logic, loop over order book to take a loan from available positions
     * @param ticks Ticks mapping of the pool
     * @param currentLoan Current loan information
     * @param amount Amount to be borrowed
     * @param minRate Minimum interest rate of a tick
     * @param maxRate Maximum interest rate of a tick
     * @param spacing Interest rate difference between two ticks
     * @return toBeRepaid Total amount to be repaid in consquence of the borrow
     */
    function borrow(
        mapping(uint256 => DataTypes.Tick) storage ticks,
        DataTypes.Loan storage currentLoan,
        uint256 amount,
        uint256 minRate,
        uint256 maxRate,
        uint256 spacing
    ) public returns (uint256 toBeRepaid) {
        uint256 remainingAmount = amount;
        uint256 rate = minRate;
        while (remainingAmount > 0 && rate <= maxRate) {
            (uint256 tickBorrowedAmount, , ) = borrowForTick(
                ticks[rate],
                currentLoan,
                DataTypes.BorrowInput({totalAmountToBorrow: remainingAmount, totalAccrualsToAllocate: 0, rate: rate})
            );

            if (tickBorrowedAmount > 0) {
                remainingAmount -= tickBorrowedAmount;

                // accruals are rounded up to prevent overflows during future withdrawals or exits
                toBeRepaid +=
                    tickBorrowedAmount +
                    AccrualsHelpers.accrualsForUp(tickBorrowedAmount, currentLoan.maturity - block.timestamp, rate);

                emit TickBorrowed(rate, tickBorrowedAmount);
            }

            rate += spacing;
        }
        if (remainingAmount > 0) revert RevolvingCreditLineErrors.RCL_NO_LIQUIDITY();
    }

    /**
     * @notice Logic for borrowing against the order book
     * @dev The borrow args are in a struct to prevent a stack too deep error
     * @dev This function is used both when borrowing and exiting, the logic being the exact same
     * @dev When borrowing, the amount of accruals to allocate is set to zero
     * @dev This function is responsible for the deciding how to allocate borrowed amounts between base and new epochs
     * @dev Tick accruals expected earnings are generally rounded down to prevent underflows when substracting
     * @param tick Target tick
     * @param currentLoan Current loan information
     * @param args Input arguments for the borrow actions
     * @return tickBorrowed Amount borrowed from the target tick
     * @return tickAccrualsAllocated Amount of accruals allocated to the target tick
     * @return tickAccrualsExpectedEarnings Amount of expected accruals accumulated until the end of the loan by the accruals allocated to the tick
     */
    function borrowForTick(
        DataTypes.Tick storage tick,
        DataTypes.Loan storage currentLoan,
        DataTypes.BorrowInput memory args
    ) public returns (uint256 tickBorrowed, uint256 tickAccrualsAllocated, uint256 tickAccrualsExpectedEarnings) {
        DataTypes.Epoch storage epoch;
        uint256 epochBorrowed = 0;
        uint256 epochAccruals = 0;
        if (tick.baseEpochsAmounts.available + tick.newEpochsAmounts.available > 0) {
            // borrow from base epoch
            // available amount and adjusted deposits can be desynchronised with zero value hence the double check
            if (tick.baseEpochsAmounts.available > 0 && tick.baseEpochsAmounts.adjustedDeposits > 0) {
                uint256 epochId = tick.currentEpochId;
                // if this is not the first borrow for that tick, we rectify the epochId
                if (tick.latestLoanId == currentLoan.id) epochId--;
                epoch = tick.epochs[epochId];
                (epochBorrowed, epochAccruals) = borrowFromBase({
                    tick: tick,
                    epoch: epoch,
                    currentLoan: currentLoan,
                    amountToBorrow: args.totalAmountToBorrow,
                    accrualsToAllocate: args.totalAccrualsToAllocate,
                    rate: args.rate
                });
            }
            // else tap into new epoch potential partial fill
            else {
                epoch = tick.epochs[tick.currentEpochId - 1];
                if (!epoch.isBaseEpoch && epoch.borrowed > 0 && epoch.deposited > epoch.borrowed) {
                    (epochBorrowed, epochAccruals) = borrowFromNew({
                        tick: tick,
                        epoch: epoch,
                        currentLoan: currentLoan,
                        amountToBorrow: args.totalAmountToBorrow,
                        accrualsToAllocate: args.totalAccrualsToAllocate,
                        rate: args.rate
                    });
                }
            }
            uint256 timeUntilMaturity = currentLoan.maturity - block.timestamp;
            args.totalAmountToBorrow -= epochBorrowed;
            tickBorrowed += epochBorrowed;
            args.totalAccrualsToAllocate -= epochAccruals;
            tickAccrualsAllocated += epochAccruals;
            tickAccrualsExpectedEarnings += AccrualsHelpers.accrualsForDown(
                epochAccruals,
                timeUntilMaturity,
                args.rate
            );

            // if amount remaining, tap into untouched new epoch
            if (args.totalAmountToBorrow > 0 && tick.newEpochsAmounts.available > 0) {
                epoch = tick.epochs[tick.currentEpochId];
                (epochBorrowed, epochAccruals) = borrowFromNew({
                    tick: tick,
                    epoch: epoch,
                    currentLoan: currentLoan,
                    amountToBorrow: args.totalAmountToBorrow,
                    accrualsToAllocate: args.totalAccrualsToAllocate,
                    rate: args.rate
                });

                tickBorrowed += epochBorrowed;
                tickAccrualsAllocated += epochAccruals;
                tickAccrualsExpectedEarnings += AccrualsHelpers.accrualsForDown(
                    epochAccruals,
                    timeUntilMaturity,
                    args.rate
                );
            }
        }
    }

    /**
     * @notice Borrow against the base epoch of the tick
     * @dev Yield factor is rounded down to prevent underflows in substractions when withdrawing in the future
     * @param tick Target tick
     * @param epoch Target epoch
     * @param currentLoan Current loan information
     * @param amountToBorrow Total amount to borrow left to allocate
     * @param accrualsToAllocate Total accruals left to allocate
     * @param rate Rate of the tick being borrowed
     * @return amountBorrowed Actual borrowed amount in the tick
     * @return accrualsAllocated Actual amount of accruals allocated to the tick
     */
    function borrowFromBase(
        DataTypes.Tick storage tick,
        DataTypes.Epoch storage epoch,
        DataTypes.Loan storage currentLoan,
        uint256 amountToBorrow,
        uint256 accrualsToAllocate,
        uint256 rate
    ) public returns (uint256 amountBorrowed, uint256 accrualsAllocated) {
        if (tick.latestLoanId < currentLoan.id) {
            epoch.isBaseEpoch = true;
            epoch.precedingLoanId = tick.latestLoanId;
            epoch.loanId = currentLoan.id;
            tick.latestLoanId = currentLoan.id;
            tick.tickLoanData[currentLoan.id].loanStartEpochId = tick.currentEpochId;
            tick.currentEpochId += 1;
        }
        (amountBorrowed, accrualsAllocated) = allocateBorrowAmounts(
            tick.baseEpochsAmounts.available,
            amountToBorrow,
            accrualsToAllocate
        );
        tick.baseEpochsAmounts.borrowed += amountBorrowed + accrualsAllocated;
        tick.baseEpochsAmounts.available -= amountBorrowed + accrualsAllocated;
        tick.yieldFactor += AccrualsHelpers
            .accrualsForDown(amountBorrowed + accrualsAllocated, currentLoan.maturity - block.timestamp, rate)
            .divDown(tick.baseEpochsAmounts.adjustedDeposits, RAY);
    }

    /**
     * @notice Borrow against the new epoch of the tick
     * @param tick Target tick
     * @param epoch Target epoch
     * @param currentLoan Current loan information
     * @param amountToBorrow Total amount to borrow left to allocate
     * @param accrualsToAllocate Total accruals left to allocate
     * @param rate Rate of the tick being borrowed
     * @return amountBorrowed Actual borrowed amount in the tick
     * @return accrualsAllocated Actual amount of accruals allocated to the tick
     */
    function borrowFromNew(
        DataTypes.Tick storage tick,
        DataTypes.Epoch storage epoch,
        DataTypes.Loan storage currentLoan,
        uint256 amountToBorrow,
        uint256 accrualsToAllocate,
        uint256 rate
    ) public returns (uint256 amountBorrowed, uint256 accrualsAllocated) {
        if (epoch.loanId < currentLoan.id) {
            epoch.loanId = currentLoan.id;
            tick.currentEpochId += 1;
        }
        uint256 epochAvailable = epoch.deposited - epoch.borrowed;
        (amountBorrowed, accrualsAllocated) = allocateBorrowAmounts(epochAvailable, amountToBorrow, accrualsToAllocate);

        uint256 earnings = AccrualsHelpers.accrualsForDown(
            amountBorrowed + accrualsAllocated,
            currentLoan.maturity - block.timestamp,
            rate
        );
        epoch.borrowed += amountBorrowed + accrualsAllocated;
        epoch.accruals += earnings;

        uint256 epochBorrowed = amountBorrowed + accrualsAllocated;
        tick.newEpochsAmounts.borrowed += epochBorrowed;
        // @dev because the amounts in each new epoch and the global amounts in new epochs
        // are accounted for separately, in some cases imprecisions can compound
        // and create underflows in the calculation below, hence the condition
        tick.newEpochsAmounts.available = epochBorrowed > tick.newEpochsAmounts.available
            ? 0
            : tick.newEpochsAmounts.available - epochBorrowed;
        tick.newEpochsAmounts.toBeAdjusted += earnings;
    }

    /*//////////////////////////////////////////////////////////////
                            REPAY
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Repay logic, loop over order book to finalize the current loan
     * @param ticks Ticks mapping of the pool
     * @param currentLoan Current loan information
     * @param lateInterestFeesRate Later repayment fees rate
     * @param minRate Minimum interest rate of a tick
     * @param maxRate Maximum interest rate of a tick
     * @param spacing Interest rate difference between two ticks
     * @param feesController Fees controller contract, handles fees calculation and distribution
     * @param repaymentPeriod The repayment period of the pool
     * @return protocolInterestFees Amount of fees paid because of the loan conditions
     * @return lateRepayInterestFees Amount of fees paid in case of repayment after maturity
     * @return earlyRepaymentAccrualReduction Amount of interest not paid due to paying back early
     */
    function repay(
        mapping(uint256 => DataTypes.Tick) storage ticks,
        DataTypes.Loan storage currentLoan,
        uint256 lateInterestFeesRate,
        uint256 minRate,
        uint256 maxRate,
        uint256 spacing,
        IFeesController feesController,
        uint256 repaymentPeriod
    )
        public
        returns (uint256 protocolInterestFees, uint256 lateRepayInterestFees, uint256 earlyRepaymentAccrualReduction)
    {
        protocolInterestFees = 0;
        uint256 currentInterestRate = minRate;
        while (currentInterestRate <= maxRate) {
            DataTypes.Tick storage tick = ticks[currentInterestRate];
            if (tick.latestLoanId == currentLoan.id || tick.newEpochsAmounts.reconfigured > 0) {
                if (block.timestamp > currentLoan.maturity) {
                    lateRepayInterestFees += registerLateRepaymentAccruals(
                        tick,
                        block.timestamp - currentLoan.maturity,
                        lateInterestFeesRate
                    );
                }
                if (block.timestamp < currentLoan.maturity - repaymentPeriod) {
                    earlyRepaymentAccrualReduction += registerEarlyRepaymentAccrualReduction(
                        tick,
                        currentLoan.maturity - block.timestamp,
                        currentInterestRate
                    );
                }

                protocolInterestFees += registerInterestFees(tick, feesController);

                uint256 availableAmount = prepareTickForNextLoan(tick, currentLoan);

                emit TickRepaid(currentInterestRate, availableAmount);
            }
            currentInterestRate += spacing;
        }
    }

    /**
     * @notice Evaluates and includes late repayment fees in tick data
     * @dev The amounts are rounded up since we are computing additions
     * @param tick Target tick
     * @param timeDelta Duration between maturity and late repay
     * @param rate Rate at which the fees accrue
     */
    function registerLateRepaymentAccruals(
        DataTypes.Tick storage tick,
        uint256 timeDelta,
        uint256 rate
    ) public returns (uint256 fees) {
        if (tick.baseEpochsAmounts.borrowed != 0) {
            fees += AccrualsHelpers.accrualsForUp(tick.baseEpochsAmounts.borrowed, timeDelta, rate);
            tick.yieldFactor += AccrualsHelpers.calculateYieldFactorIncrease(tick, timeDelta, rate);
        }
        if (tick.newEpochsAmounts.borrowed != 0) {
            uint256 newEpochsAccruals = AccrualsHelpers.accrualsForUp(tick.newEpochsAmounts.borrowed, timeDelta, rate);
            fees += newEpochsAccruals;
            tick.newEpochsAmounts.toBeAdjusted += newEpochsAccruals;
        }
        if (tick.detachedAmounts.borrowed != 0) {
            uint256 detachedAccruals = AccrualsHelpers.accrualsForUp(tick.detachedAmounts.borrowed, timeDelta, rate);
            fees += detachedAccruals;
            tick.detachedAmounts.toBeAdjusted += detachedAccruals;
        }
        if (tick.optedOutDetachedAmounts.borrowed != 0) {
            uint256 optedOutDetachedAccruals = AccrualsHelpers.accrualsForUp(
                tick.optedOutDetachedAmounts.borrowed,
                timeDelta,
                rate
            );
            fees += optedOutDetachedAccruals;
            tick.optedOutDetachedAmounts.endOfLoanValue += optedOutDetachedAccruals;
        }
    }

    /**
     * @notice Reduces registered accruals in case of an early repayment
     * @param tick Target tick
     * @param timeDelta Duration between maturity and late repay
     * @param rate Rate at which the fees accrue
     */
    function registerEarlyRepaymentAccrualReduction(
        DataTypes.Tick storage tick,
        uint256 timeDelta,
        uint256 rate
    ) public returns (uint256 earlyRepaymentAccrualReduction) {
        if (tick.baseEpochsAmounts.borrowed != 0) {
            earlyRepaymentAccrualReduction += AccrualsHelpers.accrualsForDown(
                tick.baseEpochsAmounts.borrowed,
                timeDelta,
                rate
            );
            tick.yieldFactor -= AccrualsHelpers.calculateYieldFactorDecrease(
                tick,
                AccrualsHelpers.accrualsForUp(tick.baseEpochsAmounts.borrowed, timeDelta, rate)
            );
        }
        if (tick.newEpochsAmounts.borrowed != 0) {
            uint256 accrualsReduction = AccrualsHelpers.accrualsForDown(
                tick.newEpochsAmounts.borrowed,
                timeDelta,
                rate
            );
            earlyRepaymentAccrualReduction += accrualsReduction;
            tick.newEpochsAmounts.toBeAdjusted -= accrualsReduction;
        }
        if (tick.detachedAmounts.borrowed != 0) {
            uint256 accrualsReduction = AccrualsHelpers.accrualsForDown(tick.detachedAmounts.borrowed, timeDelta, rate);
            earlyRepaymentAccrualReduction += accrualsReduction;
            tick.detachedAmounts.toBeAdjusted -= accrualsReduction;
        }
        if (tick.optedOutDetachedAmounts.borrowed != 0) {
            uint256 accrualsReduction = AccrualsHelpers.accrualsForDown(
                tick.optedOutDetachedAmounts.borrowed,
                timeDelta,
                rate
            );
            earlyRepaymentAccrualReduction += accrualsReduction;
            tick.optedOutDetachedAmounts.endOfLoanValue -= accrualsReduction;
        }
    }

    /**
     * @notice Prepares all the tick data structures for the next loan cycle
     * @dev Quantities that are substracted are rounded down while quantities added are rounded up
     * @param tick Target tick
     * @param currentLoan Current loan information
     * @return availableAmount Available amount in tick after repayment
     */
    function prepareTickForNextLoan(
        DataTypes.Tick storage tick,
        DataTypes.Loan storage currentLoan
    ) public returns (uint256 availableAmount) {
        // if last epoch was not borrowed at all, it turns directly into the next loan base epoch
        DataTypes.Epoch storage lastEpoch = tick.epochs[tick.currentEpochId];
        if (lastEpoch.borrowed == 0) {
            lastEpoch.isBaseEpoch = true;
            lastEpoch.precedingLoanId = tick.latestLoanId;
        }

        // opted out amounts are not to be adjusted into base epoch
        if (tick.newEpochsAmounts.available + tick.newEpochsAmounts.borrowed > 0) {
            uint256 optedOutToBeAdjusted = tick
                .newEpochsAmounts
                .toBeAdjusted
                .mulDown(tick.newEpochsAmounts.optedOut)
                .divDown(tick.newEpochsAmounts.available + tick.newEpochsAmounts.borrowed);
            // @dev in case where the whole new epoch was opted out, which means
            // tick.newEpochsAmounts.optedOut == tick.newEpochsAmounts.available + tick.newEpochsAmounts.borrowed
            // then in some cases the value to be withdrawn is greather than the amount to be adjusted
            // which can cause underflows
            tick.newEpochsAmounts.toBeAdjusted = optedOutToBeAdjusted > tick.newEpochsAmounts.toBeAdjusted
                ? 0
                : tick.newEpochsAmounts.toBeAdjusted - optedOutToBeAdjusted;
        }
        // wrapping up all tick action and new epochs amounts into the base epoch for the next loan
        uint256 tickAdjusted = tick.baseEpochsAmounts.adjustedDeposits +
            (tick.newEpochsAmounts.toBeAdjusted +
                tick.detachedAmounts.toBeAdjusted +
                tick.newEpochsAmounts.reconfigured).divUp(tick.yieldFactor, RAY) -
            tick.baseEpochsAmounts.adjustedOptedOut;

        uint256 tickAvailable = tickAdjusted.mulUp(tick.yieldFactor, RAY);
        // recording end of loan yield factor for further use
        tick.tickLoanData[currentLoan.id].endOfLoanYieldFactor = tick.yieldFactor;

        uint256 newBaseEpochsPositionsCount;
        if (
            tick.optedOutPositionsCount <=
            tick.baseEpochsAmounts.positionsCount +
                tick.newEpochsAmounts.positionsCount +
                tick.detachedAmounts.positionsCount
        ) {
            newBaseEpochsPositionsCount =
                tick.baseEpochsAmounts.positionsCount +
                tick.baseEpochsAmounts.reconfiguredPositionsCount +
                tick.newEpochsAmounts.positionsCount +
                tick.detachedAmounts.positionsCount -
                tick.optedOutPositionsCount;
        }
        tick.optedOutPositionsCount = 0;
        // resetting data structures
        delete tick.baseEpochsAmounts;
        delete tick.newEpochsAmounts;
        delete tick.detachedAmounts;
        delete tick.optedOutDetachedAmounts;
        tick.baseEpochsAmounts.adjustedDeposits = tickAdjusted;
        tick.baseEpochsAmounts.available = tickAvailable;
        tick.baseEpochsAmounts.positionsCount = newBaseEpochsPositionsCount;

        return tickAvailable;
    }

    /*//////////////////////////////////////////////////////////////
                            FEES
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Logic to persist the repayment fees for base epoch and new epochs
     * @param tick Target tick
     * @param feesController Address of the fees controller
     * @return fees Amount of fees accrued for the tick base epoch and the tick new epochs
     */
    function registerInterestFees(
        DataTypes.Tick storage tick,
        IFeesController feesController
    ) public returns (uint256 fees) {
        uint256 baseEpochsFees = registerBaseEpochInterestFees(tick, feesController);
        uint256 newEpochsFees = registerNewEpochsInterestFees(tick, feesController);
        uint256 detachedFees = registerDetachedInterestFees(tick, feesController);
        fees = baseEpochsFees + newEpochsFees + detachedFees;
    }

    /**
     * @notice Logic to persist the repayment fees for base epoch
     * @dev Fees are generally rounded up to reduce the yield factor as much as possible to prevent
     * underflows in future withdrawals
     * @param tick Target tick
     * @param feesController Address of the fees controller
     * @return baseEpochsFees Amount of fees accrued for the tick base epoch
     */
    function registerBaseEpochInterestFees(
        DataTypes.Tick storage tick,
        IFeesController feesController
    ) public returns (uint256 baseEpochsFees) {
        if (tick.baseEpochsAmounts.positionsCount == 0) return 0;
        uint256 depositsCurrentValue = tick.baseEpochsAmounts.adjustedDeposits.mulUp(tick.yieldFactor, RAY);
        uint256 depositsStartOfLoanValue = tick.baseEpochsAmounts.available + tick.baseEpochsAmounts.borrowed;
        uint256 baseEpochsAccruals = depositsCurrentValue - depositsStartOfLoanValue;
        baseEpochsFees = feesController.registerInterestFees(baseEpochsAccruals);
        tick.yieldFactor -= AccrualsHelpers.calculateYieldFactorDecrease(tick, baseEpochsFees);
    }

    /**
     * @notice Logic to persist the repayment fees for new epochs
     * @param tick Target tick
     * @param feesController Address of the fees controller
     * @return fees Amount of fees accrued for the tick new epochs
     */
    function registerNewEpochsInterestFees(
        DataTypes.Tick storage tick,
        IFeesController feesController
    ) public returns (uint256 fees) {
        ///@dev in case no borrow occured there are no interest fees to be taken from new epochs
        // if this condition is not checked legit exits can be DoS if available is bigger the toBeAdjusted causing an underflow below
        if (tick.newEpochsAmounts.positionsCount == 0 || tick.newEpochsAmounts.borrowed == 0) return 0;

        uint256 newEpochsAccruals = tick.newEpochsAmounts.toBeAdjusted -
            tick.newEpochsAmounts.borrowed -
            tick.newEpochsAmounts.available;
        fees = feesController.registerInterestFees(newEpochsAccruals);
        tick.newEpochsAmounts.toBeAdjusted -= fees;
    }

    /**
     * @notice Logic to persist the repayment fees for detached positions
     * @param tick Target tick
     * @param feesController Address of the fees controller
     * @return fees Amount of fees accrued for the tick new epochs
     */
    function registerDetachedInterestFees(
        DataTypes.Tick storage tick,
        IFeesController feesController
    ) public returns (uint256 fees) {
        if (tick.detachedAmounts.positionsCount > 0) {
            uint256 detachedAccruals = tick.detachedAmounts.toBeAdjusted - tick.detachedAmounts.borrowed;
            fees = feesController.registerInterestFees(detachedAccruals);
            tick.detachedAmounts.toBeAdjusted -= fees;
        }
        if (tick.optedOutDetachedAmounts.borrowed > 0) {
            uint256 optedOutDetachedAccruals = tick.optedOutDetachedAmounts.endOfLoanValue -
                tick.optedOutDetachedAmounts.borrowed;
            uint256 outputFees = feesController.registerInterestFees(optedOutDetachedAccruals);
            tick.optedOutDetachedAmounts.endOfLoanValue -= outputFees;
            fees += outputFees;
        }
    }

    /*//////////////////////////////////////////////////////////////
                            UTILS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Logic for allocating amounts to borrow between amount to borrow and accruals to allocate
     * @param epochAvailable Amount available in the target epoch
     * @param amountToBorrow Total amount to borrow
     * @param accrualsToAllocate Total amount of accruals to allocate
     * @return amountBorrowed Actual amount borrowed for the epoch
     * @return accrualsAllocated Actual amount of accruals to allocate for the epoch
     */
    function allocateBorrowAmounts(
        uint256 epochAvailable,
        uint256 amountToBorrow,
        uint256 accrualsToAllocate
    ) public view returns (uint256 amountBorrowed, uint256 accrualsAllocated) {
        if (amountToBorrow + accrualsToAllocate >= epochAvailable) {
            accrualsAllocated = accrualsToAllocate.mulDown(epochAvailable).divDown(amountToBorrow + accrualsToAllocate);
            amountBorrowed = epochAvailable - accrualsAllocated;
        } else {
            amountBorrowed = amountToBorrow;
            accrualsAllocated = accrualsToAllocate;
        }
    }
}
