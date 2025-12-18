// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../libraries/FixedPointMathLib.sol';
import './AccrualsHelpers.sol';
import './DataTypes.sol';
import './Errors.sol';

/**
 * @title PositionHelpers
 * @notice Helper functions to compute diverse position values
 * @author Atlendis Labs
 */
library PositionHelpers {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                CONSTANTS
    //////////////////////////////////////////////////////////////*/
    uint256 constant RAY = 1e27;

    /*//////////////////////////////////////////////////////////////
                        ADJUSTED AMOUNT GETTERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Gets the adjusted amount corresponding to the position depending on its history
     * @dev A position adjusted amount being mainly used to compute withdraw and exit amounts
     * This method tries to minimize it, hence the rounding down of added amounts and up of substracted amounts
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @return adjustedAmount Adjusted amount of the position
     */
    function getAdjustedAmount(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan
    ) public view returns (uint256 adjustedAmount) {
        uint256 positionEpochId = getPositionEpochId(tick, position);
        DataTypes.Epoch storage epoch = tick.epochs[positionEpochId];
        if (position.detachLoanId > 0) return getDetachedPositionAdjustedAmount(tick, position, referenceLoan);
        return position.baseDeposit.divDown(getEquivalentYieldFactor(tick, epoch, referenceLoan, position.rate), RAY);
    }

    /**
     * @notice Get the adjusted amount of a detached position
     * @param tick Target tick
     * @param position Target position
     * @param detachLoan Detach loan of the position
     * @return adjustedAmount Adjusted amount of the position
     */
    function getDetachedPositionAdjustedAmount(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage detachLoan
    ) public view returns (uint256 adjustedAmount) {
        uint256 detachLoanlateRepayFees = AccrualsHelpers.accrualsForDown(
            position.detached.borrowed,
            detachLoan.lateRepayTimeDelta,
            detachLoan.lateRepayFeeRate
        );
        uint256 detachLoanEarlyRepayAccrualReduction = AccrualsHelpers.accrualsForUp(
            position.detached.borrowed,
            detachLoan.earlyRepayTimeDelta,
            position.rate
        );
        uint256 detachLoanProtocolFees = (position.detached.expectedAccruals +
            detachLoanlateRepayFees -
            detachLoanEarlyRepayAccrualReduction).mulUp(detachLoan.interestFeesRate);
        adjustedAmount = (position.detached.borrowed +
            position.detached.expectedAccruals +
            detachLoanlateRepayFees -
            detachLoanEarlyRepayAccrualReduction -
            detachLoanProtocolFees).divDown(tick.tickLoanData[position.detachLoanId].endOfLoanYieldFactor, RAY);
    }

    /**
     * @notice Gets the equivalent yield factor for the target epoch depending on its borrow history
     * @dev A position equivalent yield factor being mainly used as a denominator to compute an adjusted amount
     * The goal is to minimize the adjusted amount, and thus to maximize the equivalent yield factor, hence the rounding up
     * @param tick Target tick
     * @param epoch Target epoch
     * @param referenceLoan Either first loan or detach loan of the position
     * @return equivalentYieldFactor Equivalent yield factor of the position
     */
    function getEquivalentYieldFactor(
        DataTypes.Tick storage tick,
        DataTypes.Epoch storage epoch,
        DataTypes.Loan storage referenceLoan,
        uint256 rate
    ) public view returns (uint256 equivalentYieldFactor) {
        if (epoch.isBaseEpoch) {
            equivalentYieldFactor = tick.tickLoanData[epoch.precedingLoanId].endOfLoanYieldFactor;
        } else {
            uint256 accrualsDown = epoch.accruals +
                AccrualsHelpers.accrualsForDown(
                    epoch.borrowed,
                    referenceLoan.lateRepayTimeDelta,
                    referenceLoan.lateRepayFeeRate
                ) -
                AccrualsHelpers.accrualsForUp(epoch.borrowed, referenceLoan.earlyRepayTimeDelta, rate);
            uint256 accrualsUp = epoch.accruals +
                AccrualsHelpers.accrualsForUp(
                    epoch.borrowed,
                    referenceLoan.lateRepayTimeDelta,
                    referenceLoan.lateRepayFeeRate
                ) -
                AccrualsHelpers.accrualsForDown(epoch.borrowed, referenceLoan.earlyRepayTimeDelta, rate);
            uint256 protocolFees = accrualsUp.mulUp(referenceLoan.interestFeesRate);
            uint256 endOfLoanValue = epoch.deposited + accrualsDown - protocolFees;

            equivalentYieldFactor = tick.tickLoanData[epoch.loanId].endOfLoanYieldFactor.mulUp(epoch.deposited).divUp(
                endOfLoanValue
            );
        }
    }

    /*//////////////////////////////////////////////////////////////
                        POSITION CURRENT VALUE                      
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Gets the position current overall value
     * Holds in all cases whatever the position status
     * Returns the exact position value including non repaid interests of current loan
     * @dev A position current value being mainly used to compute withdraw amounts, results are rounded down
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return currentValue Current value of the position
     */
    function getPositionCurrentValue(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) public view returns (uint256) {
        // position reconfigured during a preceding loan
        if (position.reconfigured.depositLoanId > tick.latestLoanId) return position.baseDeposit;

        uint256 positionEpochId = getPositionEpochId(tick, position);
        // current epoch position
        if (positionEpochId == tick.currentEpochId) return position.baseDeposit;

        // position opted out during a preceding loan
        if (position.optOutLoanId > 0) {
            bool optOutLoanRepaid = currentLoan.maturity == 0 || (position.optOutLoanId < currentLoan.id);
            if (optOutLoanRepaid)
                return
                    getAdjustedAmount(tick, position, referenceLoan).mulDown(
                        tick.tickLoanData[position.optOutLoanId].endOfLoanYieldFactor,
                        RAY
                    ) - position.reconfigured.reconfiguredAmount;
        }

        // position detached during the current loan
        if (position.detachLoanId > 0) {
            bool detachLoanRepaid = currentLoan.maturity == 0 || (position.detachLoanId < currentLoan.id);
            if (!detachLoanRepaid) return getCurrentLoanDetachedPositionValue(position, currentLoan);
        }

        // new epochs positions
        if (
            (currentLoan.maturity > 0) &&
            (tick.latestLoanId == currentLoan.id) &&
            (positionEpochId > tick.tickLoanData[tick.latestLoanId].loanStartEpochId)
        ) return getNewEpochsPositionCurrentValue(tick, position, currentLoan);

        // base epoch positions
        return getBaseEpochPositionCurrentValue(tick, position, referenceLoan, currentLoan);
    }

    /**
     * @notice Get the current value of a position that was detached during the current loan
     * @param position Target position
     * @param currentLoan Current loan information
     * @return currentValue Current value of the position
     */
    function getCurrentLoanDetachedPositionValue(
        DataTypes.Position storage position,
        DataTypes.Loan storage currentLoan
    ) private view returns (uint256) {
        // if current timestamp is after maturity, the position is entitled to late repayment fees
        if (block.timestamp > currentLoan.maturity) {
            uint256 lateRepayTimeDelta = block.timestamp - currentLoan.maturity;
            uint256 lateRepayFees = AccrualsHelpers.accrualsForDown(
                position.detached.borrowed,
                lateRepayTimeDelta,
                currentLoan.lateRepayFeeRate
            );
            return
                position.detached.borrowed +
                position.detached.expectedAccruals +
                lateRepayFees -
                position.reconfigured.reconfiguredAmount;
        }
        // if current timestamp is before maturity, the position is only entitled to part of its accruals
        else {
            uint256 timeUntilMaturity = currentLoan.maturity - block.timestamp;
            // while we are generally trying to minimise the global position value, which would mean maximising
            // the unrealised interests here, that does not work in this case since we are already minimising the accruals
            // minimising the accruals while maximising the unrealized interests would create overflows
            uint256 unrealizedInterests = AccrualsHelpers.accrualsForDown(
                position.detached.borrowed,
                timeUntilMaturity,
                position.rate
            );
            return
                position.detached.borrowed +
                position.detached.expectedAccruals -
                unrealizedInterests -
                position.reconfigured.reconfiguredAmount;
        }
    }

    /**
     * @notice Get the current value of a new epoch position
     * @param tick Target tick
     * @param position Target position
     * @param currentLoan Current loan information
     * @return currentValue Current value of the position
     */
    function getNewEpochsPositionCurrentValue(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage currentLoan
    ) private view returns (uint256) {
        uint256 positionEpochId = getPositionEpochId(tick, position);
        DataTypes.Epoch storage epoch = tick.epochs[positionEpochId];
        // if current timestamp is after maturity, the position is entitled to late repayment fees
        if (block.timestamp > currentLoan.maturity) {
            uint256 lateRepayTimeDelta = block.timestamp - currentLoan.maturity;
            uint256 lateRepayFees = AccrualsHelpers.accrualsForDown(
                epoch.borrowed,
                lateRepayTimeDelta,
                currentLoan.lateRepayFeeRate
            );
            return
                position.baseDeposit +
                (epoch.accruals + lateRepayFees).mulDown(position.baseDeposit).divDown(epoch.deposited) -
                position.reconfigured.reconfiguredAmount;
        }
        // if current timestamp is before maturity, the position is only entitled to part of its accruals
        else {
            uint256 timeUntilMaturity = currentLoan.maturity - block.timestamp;
            // while we are generally trying to minimise the global position value, which would mean maximising
            // the unrealised interests here, that does not work in this case since we are already minimising the accruals
            // minimising the accruals while maximising the unrealized interests would create underflows
            uint256 unrealizedInterests = AccrualsHelpers.accrualsForDown(
                epoch.borrowed,
                timeUntilMaturity,
                position.rate
            );

            uint256 realizedInterest;
            if (unrealizedInterests < epoch.accruals) realizedInterest = epoch.accruals - unrealizedInterests;

            return
                position.baseDeposit +
                realizedInterest.mulDown(position.baseDeposit).divDown(epoch.deposited) -
                position.reconfigured.reconfiguredAmount;
        }
    }

    /**
     * @notice Get the current value of a base epoch position
     * @param tick Target tick
     * @param position Target position
     * @param currentLoan Current loan information
     * @return currentValue Current value of the position
     */
    function getBaseEpochPositionCurrentValue(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) private view returns (uint256) {
        // all base epochs verify the position value = adjusted value * current yield factor formula
        // we compute the last exact yield factor depending on the state of the loan maturity
        uint256 newYieldFactor = tick.yieldFactor;
        uint256 referenceTimestamp = currentLoan.nonStandardProcedureTimestamp > 0
            ? currentLoan.nonStandardProcedureTimestamp
            : block.timestamp;

        // if current timestamp is after maturity, the position is entitled to late repayment fees
        if (referenceTimestamp > currentLoan.maturity) {
            uint256 lateRepayFeesYieldFactorDelta = AccrualsHelpers.calculateYieldFactorIncrease(
                tick,
                referenceTimestamp - currentLoan.maturity,
                currentLoan.lateRepayFeeRate
            );
            newYieldFactor += lateRepayFeesYieldFactorDelta;
        }
        // if current timestamp is before maturity, the position is only entitled to part of its accruals
        else {
            // even though we generally want to minimise yield factor, and here that would bring us to
            // maximise its decrease, this does not work here because it creates underflows when exiting
            // since we generally minimise the yield factor's increase, we also need to minimise its
            // decrease here not to create any potential problems
            uint256 unrealizedYieldFactorIncrease = AccrualsHelpers.calculateYieldFactorIncrease(
                tick,
                currentLoan.maturity - referenceTimestamp,
                position.rate
            );
            newYieldFactor -= unrealizedYieldFactorIncrease;
        }

        return
            getAdjustedAmount(tick, position, referenceLoan).mulDown(newYieldFactor, RAY) -
            position.reconfigured.reconfiguredAmount;
    }

    /*//////////////////////////////////////////////////////////////
                POSITION START AND END OF LOAN VALUES
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Gets the position value at the start of the current loan
     * @dev Only holds when the position is currently borrowed
     * @dev Is used to evaluate current loan earnings for a specific position
     * @dev A position start of loan value being mainly used to compute accruals by being substracted, results are rounded up
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return positionValue Start of loan value of the position
     */
    function getPositionStartOfLoanValue(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) public view returns (uint256 positionValue) {
        if (position.detachLoanId > 0) {
            bool detachLoanRepaid = currentLoan.maturity == 0 || (position.detachLoanId < currentLoan.id);
            if (!detachLoanRepaid) return position.detached.borrowed;
        }
        uint256 positionEpochId = getPositionEpochId(tick, position);
        uint256 loanStartEpochId = tick.tickLoanData[tick.latestLoanId].loanStartEpochId;
        if ((positionEpochId < loanStartEpochId) || position.detached.borrowed > 0) {
            uint256 precedingLoanId = tick.epochs[loanStartEpochId].precedingLoanId;
            positionValue = getAdjustedAmount(tick, position, referenceLoan).mulDown(
                tick.tickLoanData[precedingLoanId].endOfLoanYieldFactor,
                RAY
            );
        } else {
            positionValue = position.baseDeposit;
        }
    }

    /**
     * @notice Gets the position value at the end of the current loan
     * @dev Only holds when the position is currently borrowed
     * @dev Is used to evaluate expected end of loan earnings for a specific position
     * @dev A position end of loan value being mainly used to compute accruals, results are rounded down
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return positionValue Expected value of the position at the end of the current loan
     */
    function getPositionEndOfLoanValue(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) public view returns (uint256 positionValue) {
        uint256 positionEpochId = getPositionEpochId(tick, position);
        if (position.optOutLoanId > 0) {
            bool optOutLoanRepaid = currentLoan.maturity == 0 || (position.optOutLoanId < currentLoan.id);
            if (optOutLoanRepaid)
                return
                    getAdjustedAmount(tick, position, referenceLoan).mulDown(
                        tick.tickLoanData[position.optOutLoanId].endOfLoanYieldFactor,
                        RAY
                    );
        }

        if (position.detachLoanId > 0) {
            bool detachLoanRepaid = (position.detachLoanId < currentLoan.id) || currentLoan.maturity == 0;
            if (!detachLoanRepaid) return position.detached.borrowed + position.detached.expectedAccruals;
        }

        if (
            position.detached.borrowed > 0 || (positionEpochId <= tick.tickLoanData[tick.latestLoanId].loanStartEpochId)
        ) {
            return getAdjustedAmount(tick, position, referenceLoan).mulDown(tick.yieldFactor, RAY);
        }

        DataTypes.Epoch storage epoch = tick.epochs[positionEpochId];
        uint256 endOfLoanInterest = epoch.accruals.mulDown(position.baseDeposit).divDown(epoch.deposited);
        return position.baseDeposit + endOfLoanInterest;
    }

    /*//////////////////////////////////////////////////////////////
                            POSITION REPARTITION
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Gets the repartition of the position between borrowed an unborrowed amount
     * @dev The borrowed amount does not include pending interest for the current loan
     * @dev Holds in all cases, whether the position is borrowed or not
     * @dev A position unborrowed amounts being mainly used to compute withdrawals, results are rounded down
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return unborrowedAmount Amount that is not currently borrowed, and can be withdrawn
     * @return borrowedAmount Amount that is currently borrowed
     */
    function getPositionRepartition(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) public view returns (uint256 unborrowedAmount, uint256 borrowedAmount) {
        // current epoch position
        if (tick.currentEpochId == 0) return (position.baseDeposit, 0);

        // position reconfigured during a preceding loan
        if (position.reconfigured.depositLoanId > tick.latestLoanId) return (position.baseDeposit, 0);

        // position opted out during a preceding loan
        if (position.optOutLoanId > 0) {
            bool optOutLoanRepaid = (position.optOutLoanId < currentLoan.id) || currentLoan.maturity == 0;
            if (optOutLoanRepaid) {
                unborrowedAmount = getAdjustedAmount(tick, position, referenceLoan).mulDown(
                    tick.tickLoanData[position.optOutLoanId].endOfLoanYieldFactor,
                    RAY
                );
                return (unborrowedAmount - position.reconfigured.reconfiguredAmount, 0);
            }
        }

        // position detached during current loan
        if (position.detachLoanId > 0) {
            bool detachLoanRepaid = currentLoan.maturity == 0 || (position.detachLoanId < currentLoan.id);
            if (!detachLoanRepaid) return (0, position.detached.borrowed);
        }

        // unborrowed positions
        if (currentLoan.maturity == 0 || tick.latestLoanId < currentLoan.id) {
            uint256 adjustedAmount = getAdjustedAmount(tick, position, referenceLoan);
            unborrowedAmount = adjustedAmount.mulDown(tick.yieldFactor, RAY);
            return (unborrowedAmount, 0);
        }

        // borrowed base epoch positions
        uint256 positionEpochId = getPositionEpochId(tick, position);
        if (positionEpochId <= tick.tickLoanData[tick.latestLoanId].loanStartEpochId) {
            uint256 adjustedAmount = getAdjustedAmount(tick, position, referenceLoan);
            unborrowedAmount = tick.baseEpochsAmounts.available.mulDown(adjustedAmount).divDown(
                tick.baseEpochsAmounts.adjustedDeposits
            );
            borrowedAmount = tick.baseEpochsAmounts.borrowed.mulUp(adjustedAmount).divUp(
                tick.baseEpochsAmounts.adjustedDeposits
            );
            return (unborrowedAmount, borrowedAmount);
        }

        // borrowed and unborrowed new epoch positions
        DataTypes.Epoch storage epoch = tick.epochs[positionEpochId];
        if (epoch.deposited == 0) return (0, 0);
        uint256 epochAvailable = epoch.borrowed > epoch.deposited ? 0 : epoch.deposited - epoch.borrowed;
        unborrowedAmount = epochAvailable.mulDown(position.baseDeposit).divDown(epoch.deposited);
        borrowedAmount = epoch.borrowed.mulUp(position.baseDeposit).divUp(epoch.deposited);
        return (unborrowedAmount, borrowedAmount);
    }

    /*//////////////////////////////////////////////////////////////
                            POSITION LOAN SHARE
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the position start of loan, current and end of loan values in the context of an exit
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @param exitProportion Percentage of the position to exit
     * @return currentPositionValue Current value of the position
     * @return startOfLoanPositionValue Value of the position at the start of the current loan
     * @return endOfLoanPositionValue Value of the position at the end of the current loan
     */
    function getPositionValues(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 exitProportion
    )
        public
        view
        returns (uint256 currentPositionValue, uint256 startOfLoanPositionValue, uint256 endOfLoanPositionValue)
    {
        currentPositionValue = getPositionCurrentValue(tick, position, referenceLoan, currentLoan).mulDown(
            exitProportion,
            RAY
        );
        startOfLoanPositionValue = getPositionStartOfLoanValue(tick, position, referenceLoan, currentLoan).mulDown(
            exitProportion,
            RAY
        );
        endOfLoanPositionValue = getPositionEndOfLoanValue(tick, position, referenceLoan, currentLoan).mulDown(
            exitProportion,
            RAY
        );
    }

    /*//////////////////////////////////////////////////////////////
                        POSITION EPOCHID GETTER
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the epoch id of the position
     * @dev If the position was created during a reconfigure action, its epoch id is undefined at minting time
     * It is left to be defined by the last epoch id of the current loan for the target tick
     * @param tick Target tick
     * @param position Target position
     */
    function getPositionEpochId(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position
    ) public view returns (uint256 positionEpochId) {
        if (position.reconfigured.depositLoanId > 0) {
            if (position.reconfigured.depositLoanId > tick.latestLoanId) {
                return tick.currentEpochId;
            } else {
                return tick.tickLoanData[position.reconfigured.depositLoanId].loanStartEpochId;
            }
        }
        return position.epochId;
    }
}
