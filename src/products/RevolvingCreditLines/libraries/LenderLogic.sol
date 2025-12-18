// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../common/fees/interfaces/IFeesController.sol';
import '../../../libraries/FixedPointMathLib.sol';
import './AccrualsHelpers.sol';
import './BorrowerLogic.sol';
import './DataTypes.sol';
import './Errors.sol';
import './PositionHelpers.sol';

/**
 * @title LenderLogic
 * @author Atlendis Labs
 */
library LenderLogic {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/
    /**
     * @notice Emitted when a position is exited and a part or the full borrowed amount is redistributed to the tick
     * @param rate Rate of the tick
     * @param borrowedAmount Amount of borrowed funds in the recipient tick
     */
    event ExitedAmountRedistributedInTick(uint256 indexed rate, uint256 borrowedAmount);

    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                CONSTANTS
    //////////////////////////////////////////////////////////////*/
    uint256 constant RAY = 1e27;

    /*//////////////////////////////////////////////////////////////
                            DEPOSIT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Logic for lenders depositing a position
     * @dev Deposits are rounded up to favorize the protocol and prevent underflows when withdrawing
     * @param tick Target tick
     * @param currentLoan Current loan information
     * @param amount Amount deposited
     */
    function deposit(DataTypes.Tick storage tick, DataTypes.Loan storage currentLoan, uint256 amount) public {
        // deposit in new epoch because tick is borrowed
        if ((currentLoan.maturity > 0) && (tick.latestLoanId == currentLoan.id)) {
            tick.newEpochsAmounts.toBeAdjusted += amount;
            tick.newEpochsAmounts.available += amount;
            tick.newEpochsAmounts.positionsCount++;
            tick.epochs[tick.currentEpochId].deposited += amount;
            tick.epochs[tick.currentEpochId].positionsCount++;
        }
        // deposit in base epoch when tick is not borrowed
        else {
            tick.baseEpochsAmounts.available += amount;
            tick.baseEpochsAmounts.adjustedDeposits += amount.divUp(tick.yieldFactor, RAY);
            tick.baseEpochsAmounts.positionsCount++;
        }
    }

    /*//////////////////////////////////////////////////////////////
                            UPDATE RATE
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Logic for updating the rate of a position
     * @param position Target position
     * @param tick Current tick of the position
     * @param newTick New tick of the position
     * @param currentLoan Current loan information
     * @param referenceLoan Either first loan or detach loan of the position
     * @param newRate New rate
     * @return updatedAmount Amount of funds updated
     */
    function updateRate(
        DataTypes.Position storage position,
        DataTypes.Tick storage tick,
        DataTypes.Tick storage newTick,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 newRate
    ) public returns (uint256 updatedAmount) {
        updatedAmount = withdraw(tick, position, type(uint256).max, referenceLoan, currentLoan);
        deposit(newTick, currentLoan, updatedAmount);

        position.baseDeposit = updatedAmount;
        position.rate = newRate;
        position.epochId = newTick.currentEpochId;
        position.detachLoanId = 0;
        delete position.detached;
        delete position.reconfigured;
    }

    /**
     * @notice Logic for updating the rate of a reconfigured position
     * @param position Target position
     * @param tick Current tick of the position
     * @param newTick New tick of the position
     * @param newRate New rate
     * @return updatedAmount Amount of funds updated
     */
    function updateRateReconfigured(
        DataTypes.Position storage position,
        DataTypes.Tick storage tick,
        DataTypes.Tick storage newTick,
        uint256 newRate
    ) public returns (uint256 updatedAmount) {
        //update old tick
        tick.newEpochsAmounts.reconfigured -= position.baseDeposit;
        tick.baseEpochsAmounts.reconfiguredPositionsCount--;

        // update new tick
        newTick.newEpochsAmounts.reconfigured += position.baseDeposit;
        newTick.baseEpochsAmounts.reconfiguredPositionsCount++;

        // update position
        position.rate = newRate;
        updatedAmount = position.baseDeposit;
    }

    /*//////////////////////////////////////////////////////////////
                            WITHDRAW
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation logic for withdrawal actions
     * @dev Used for both withdraw and update rate actions
     * @param position Target position
     * @param tick Target tick
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @param amountToWithdraw Amount of funds to withdraw from the tick
     * @param minDepositAmount Minimum amount of funds that must be held in a position
     */
    function validateWithdraw(
        DataTypes.Position storage position,
        DataTypes.Tick storage tick,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 amountToWithdraw,
        uint256 minDepositAmount
    ) external view {
        if (currentLoan.maturity > 0 && position.reconfigured.depositLoanId > currentLoan.id)
            revert RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER();
        if (position.creationTimestamp == block.timestamp) revert RevolvingCreditLineErrors.RCL_TIMELOCK();

        (, uint256 borrowedAmount) = PositionHelpers.getPositionRepartition(tick, position, referenceLoan, currentLoan);
        if (borrowedAmount > 0) revert RevolvingCreditLineErrors.RCL_POSITION_BORROWED();
        uint256 positionCurrentValue = PositionHelpers.getPositionCurrentValue(
            tick,
            position,
            referenceLoan,
            currentLoan
        );
        if (amountToWithdraw != type(uint256).max && amountToWithdraw > positionCurrentValue)
            revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_HIGH();
        if (amountToWithdraw != type(uint256).max && positionCurrentValue - amountToWithdraw < minDepositAmount)
            revert RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW();
        if (amountToWithdraw < minDepositAmount) revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW();
    }

    /**
     * @notice Logic for withdrawing an unborrowed position
     * @dev Can only be called either when there's no loan ongoing or the target position is not currently borrowed
     * @dev expectedWithdrawnAmount set to type(uint256).max means a full withdraw
     * @dev Withdrawing are rounded down to prevent underflows when substracting amounts
     * @param tick Target tick
     * @param position Target position
     * @param expectedWithdrawnAmount Requested withdrawal amount
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return withdrawnAmount Actual withdrawn amount
     */
    function withdraw(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        uint256 expectedWithdrawnAmount,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) public returns (uint256 withdrawnAmount) {
        uint256 positionCurrentValue = PositionHelpers.getPositionCurrentValue(
            tick,
            position,
            referenceLoan,
            currentLoan
        );

        bool isFullWithdraw = expectedWithdrawnAmount == type(uint256).max;
        withdrawnAmount = isFullWithdraw ? positionCurrentValue : expectedWithdrawnAmount;

        // if the position was opted out, its value has already been removed from the tick data
        // @dev an opted out position that was withdrawn is necessary from an older loan
        if (position.optOutLoanId > 0) {
            return positionCurrentValue;
        }

        // when the tick is not borrowed, all positions are part of the base epoch
        if (currentLoan.maturity == 0 || tick.latestLoanId < currentLoan.id) {
            uint256 adjustedAmountToWithdraw = withdrawnAmount.divDown(tick.yieldFactor, RAY);
            safeSubstractBaseEpochAmounts({
                tick: tick,
                shouldDecreasePositionCount: isFullWithdraw,
                borrowedAmountToWithdraw: 0,
                availableAmountToWithdraw: withdrawnAmount,
                adjustedDepositsAmountToWithdraw: adjustedAmountToWithdraw,
                adjustedOptedOutAmountToWithdraw: 0
            });
        }
        // when a loan is ongoing, only the current epoch is not borrowed
        else {
            if (tick.currentEpochId != PositionHelpers.getPositionEpochId(tick, position))
                revert RevolvingCreditLineErrors.RCL_LOAN_RUNNING();

            safeSubstractNewEpochsAmounts({
                tick: tick,
                shouldDecreasePositionCount: isFullWithdraw,
                borrowedAmountToWithdraw: 0,
                availableAmountToWithdraw: withdrawnAmount,
                toBeAdjustedAmountToWithdraw: withdrawnAmount,
                optedOutAmountToWithdraw: 0
            });

            safeSubstractEpochStruct({
                tick: tick,
                epochId: tick.currentEpochId,
                shouldDecreasePositionCount: isFullWithdraw,
                borrowedAmountToWithdraw: 0,
                depositedAmountToWithdraw: withdrawnAmount,
                accrualsToWithdraw: 0
            });
        }

        // @dev in the case of partial withdraw base epoch positions or detached positions, especially
        // after successive loan cycles, it is ok to update the base deposit value as well as the epoch id
        // of the position itself, and not update the base epoch amounts struc, because the adjusted
        // amounts stay constant thanks to the adjusted amount = actual amount / yield factor formula
        if (!isFullWithdraw) {
            position.baseDeposit = positionCurrentValue - expectedWithdrawnAmount;
            position.epochId = tick.currentEpochId;
            position.detachLoanId = 0;
            delete position.detached;
            delete position.reconfigured;
        }
    }

    /*//////////////////////////////////////////////////////////////
                            OPT OUT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation logic for position opting out
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     */
    function validateOptOut(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) external view {
        if (position.reconfigured.depositLoanId > currentLoan.id)
            revert RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER();
        if (position.optOutLoanId > 0) revert RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT();
        (, uint256 borrowedAmount) = PositionHelpers.getPositionRepartition(tick, position, referenceLoan, currentLoan);
        if (borrowedAmount == 0) revert RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED();
        if (block.timestamp > currentLoan.maturity) revert RevolvingCreditLineErrors.RCL_MATURITY_PASSED();
    }

    /**
     * @notice Mark the position as optedOut and register the optedOut amount in the ticks
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     */
    function optOut(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) external {
        if (position.detachLoanId == currentLoan.id) {
            updateOptedOutDetachedAmounts(tick, position.detached.borrowed, position.detached.expectedAccruals);
            safeSubstractDetachedAmounts({
                tick: tick,
                shouldDecreasePositionCount: true,
                borrowedAmountToWithdraw: position.detached.borrowed,
                toBeAdjustedAmountToWithdraw: position.detached.borrowed + position.detached.expectedAccruals
            });
        }
        // if the position is from the base epoch, the adjusted amount to remove at the end of the loan is known in advance
        else if (
            PositionHelpers.getPositionEpochId(tick, position) <= tick.tickLoanData[tick.latestLoanId].loanStartEpochId
        ) {
            tick.optedOutPositionsCount++;
            tick.baseEpochsAmounts.adjustedOptedOut += PositionHelpers.getAdjustedAmount(tick, position, referenceLoan);
        }
        // if the position is from a new epoch, the exact earnings to be removed at the end of the loan will be computed later
        else {
            tick.optedOutPositionsCount++;
            tick.newEpochsAmounts.optedOut += position.baseDeposit;
        }
        position.optOutLoanId = currentLoan.id;
    }

    /*//////////////////////////////////////////////////////////////
                            DETACH
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation logic for position detaching, which is withdrawing the unmatched part of the position when borrowed
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @param minDepositAmount Minimum amount a position can hold in the protocol
     * @param owner Current owner of the position
     */
    function validateDetach(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 minDepositAmount,
        address owner
    ) external view {
        if (owner != msg.sender) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();

        if (currentLoan.maturity == 0) revert RevolvingCreditLineErrors.RCL_NO_LOAN_RUNNING();

        (uint256 unborrowedAmount, uint256 borrowedAmount) = PositionHelpers.getPositionRepartition(
            tick,
            position,
            referenceLoan,
            currentLoan
        );

        if (unborrowedAmount == 0) revert RevolvingCreditLineErrors.RCL_POSITION_FULLY_BORROWED();
        if (borrowedAmount == 0) revert RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED();

        uint256 endOfLoanPositionValue = PositionHelpers.getPositionEndOfLoanValue(
            tick,
            position,
            referenceLoan,
            currentLoan
        );
        if (endOfLoanPositionValue - unborrowedAmount < minDepositAmount)
            revert RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW();
        if (unborrowedAmount < minDepositAmount) revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW();
    }

    /**
     * @notice Logic for withdrawing the unborrowed part of a borrowed position
     * @dev Can only be called if the position is partially borrowed
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return unborrowedAmount Position unborrowed amount that was withdrawn
     */
    function detach(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    ) external returns (uint256 unborrowedAmount) {
        uint256 borrowedAmount;
        (unborrowedAmount, borrowedAmount) = PositionHelpers.getPositionRepartition(
            tick,
            position,
            referenceLoan,
            currentLoan
        );
        uint256 endOfLoanPositionValue = PositionHelpers.getPositionEndOfLoanValue(
            tick,
            position,
            referenceLoan,
            currentLoan
        );
        uint256 accruals = endOfLoanPositionValue - borrowedAmount - unborrowedAmount;

        uint256 loanStartEpochId = tick.tickLoanData[tick.latestLoanId].loanStartEpochId;
        uint256 positionEpochId = PositionHelpers.getPositionEpochId(tick, position);
        if (positionEpochId <= loanStartEpochId && position.optOutLoanId == currentLoan.id) {
            updateOptedOutDetachedAmounts(tick, borrowedAmount, accruals);
            detachBaseEpochOptedOutPosition(tick, position, referenceLoan, unborrowedAmount, borrowedAmount);
        } else if (positionEpochId <= loanStartEpochId) {
            detachBaseEpochPosition(tick, position, referenceLoan, unborrowedAmount, borrowedAmount, accruals);
        } else if (position.optOutLoanId == currentLoan.id) {
            updateOptedOutDetachedAmounts(tick, borrowedAmount, accruals);
            detachNewEpochOptedOutPosition(
                tick,
                position,
                unborrowedAmount,
                borrowedAmount,
                accruals,
                endOfLoanPositionValue
            );
        } else {
            detachNewEpochPosition(tick, position, unborrowedAmount, borrowedAmount, accruals, endOfLoanPositionValue);
        }

        position.detached = DataTypes.PositionDetachedAmounts({borrowed: borrowedAmount, expectedAccruals: accruals});
        position.detachLoanId = currentLoan.id;
    }

    /**
     * @notice Update the optedOut detached amounts
     * @param tick Target tick
     * @param borrowedAmount The borrowedAmount
     * @param accruals The accruals
     */
    function updateOptedOutDetachedAmounts(
        DataTypes.Tick storage tick,
        uint256 borrowedAmount,
        uint256 accruals
    ) public {
        tick.optedOutDetachedAmounts.borrowed += borrowedAmount;
        tick.optedOutDetachedAmounts.endOfLoanValue += borrowedAmount + accruals;
    }

    /**
     * @notice Detach a base epoch position that has been opted out before
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param unborrowedAmount Unborrowed part of the target position
     * @param borrowedAmount Borrowed part of the target position
     */
    function detachBaseEpochOptedOutPosition(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        uint256 unborrowedAmount,
        uint256 borrowedAmount
    ) public {
        tick.optedOutPositionsCount--;

        uint256 adjustedAmount = PositionHelpers.getAdjustedAmount(tick, position, referenceLoan);
        safeSubstractBaseEpochAmounts({
            tick: tick,
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            adjustedDepositsAmountToWithdraw: adjustedAmount,
            adjustedOptedOutAmountToWithdraw: adjustedAmount
        });
    }

    /**
     * @notice Detach a base epoch position that is active
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param unborrowedAmount Unborrowed part of the target position
     * @param borrowedAmount Borrowed part of the target position
     * @param accruals Amount of accruals the position will accrue for the current loan
     */
    function detachBaseEpochPosition(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        uint256 unborrowedAmount,
        uint256 borrowedAmount,
        uint256 accruals
    ) public {
        tick.detachedAmounts.positionsCount++;
        tick.detachedAmounts.borrowed += borrowedAmount;
        tick.detachedAmounts.toBeAdjusted += borrowedAmount + accruals;

        uint256 adjustedAmount = PositionHelpers.getAdjustedAmount(tick, position, referenceLoan);
        safeSubstractBaseEpochAmounts({
            tick: tick,
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            adjustedDepositsAmountToWithdraw: adjustedAmount,
            adjustedOptedOutAmountToWithdraw: 0
        });
    }

    /**
     * @notice Detach a new epoch position that has been opted out
     * @param tick Target tick
     * @param position Target position
     * @param unborrowedAmount Unborrowed part of the target position
     * @param borrowedAmount Borrowed part of the target position
     * @param accruals Amount of accruals the position will accrue for the current loan
     * @param endOfLoanPositionValue Value of the target position and the end of the current loan
     */
    function detachNewEpochOptedOutPosition(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        uint256 unborrowedAmount,
        uint256 borrowedAmount,
        uint256 accruals,
        uint256 endOfLoanPositionValue
    ) public {
        tick.optedOutPositionsCount--;

        safeSubstractNewEpochsAmounts({
            tick: tick,
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            toBeAdjustedAmountToWithdraw: endOfLoanPositionValue,
            optedOutAmountToWithdraw: position.baseDeposit
        });

        safeSubstractEpochStruct({
            tick: tick,
            epochId: PositionHelpers.getPositionEpochId(tick, position),
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            depositedAmountToWithdraw: position.baseDeposit,
            accrualsToWithdraw: accruals
        });
    }

    /**
     * @notice Detach a new epoch position that is active
     * @param tick Target tick
     * @param position Target position
     * @param unborrowedAmount Unborrowed part of the target position
     * @param borrowedAmount Borrowed part of the target position
     * @param accruals Amount of accruals the position will accrue for the current loan
     * @param endOfLoanPositionValue Value of the target position and the end of the current loan
     */
    function detachNewEpochPosition(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        uint256 unborrowedAmount,
        uint256 borrowedAmount,
        uint256 accruals,
        uint256 endOfLoanPositionValue
    ) public {
        tick.detachedAmounts.positionsCount++;
        tick.detachedAmounts.borrowed += borrowedAmount;
        tick.detachedAmounts.toBeAdjusted += borrowedAmount + accruals;

        safeSubstractNewEpochsAmounts({
            tick: tick,
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            toBeAdjustedAmountToWithdraw: endOfLoanPositionValue,
            optedOutAmountToWithdraw: 0
        });

        safeSubstractEpochStruct({
            tick: tick,
            epochId: PositionHelpers.getPositionEpochId(tick, position),
            shouldDecreasePositionCount: true,
            borrowedAmountToWithdraw: borrowedAmount,
            depositedAmountToWithdraw: position.baseDeposit,
            accrualsToWithdraw: accruals
        });
    }

    /*//////////////////////////////////////////////////////////////
                            EXIT PREPARATION
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation logic for exit actions
     * @param position Target position
     * @param tick Target tick
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @param borrowedAmountToExit Borrowed amount from the position to exit
     * @param minDepositAmount Minimum amount of funds that must be held in a position
     */
    function validateExit(
        DataTypes.Position storage position,
        DataTypes.Tick storage tick,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 borrowedAmountToExit,
        uint256 minDepositAmount
    ) external view {
        if (position.reconfigured.depositLoanId > currentLoan.id)
            revert RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER();
        (uint256 unborrowedAmount, uint256 borrowedAmount) = PositionHelpers.getPositionRepartition(
            tick,
            position,
            referenceLoan,
            currentLoan
        );
        if ((unborrowedAmount > 0) && borrowedAmountToExit != type(uint256).max)
            revert RevolvingCreditLineErrors.RCL_POSITION_NOT_FULLY_BORROWED();
        if (borrowedAmount == 0) revert RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED();
        if (position.optOutLoanId > 0) revert RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT();
        if (block.timestamp > currentLoan.maturity) revert RevolvingCreditLineErrors.RCL_CANNOT_EXIT();
        if (borrowedAmountToExit != type(uint256).max && borrowedAmountToExit > borrowedAmount)
            revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_HIGH();
        if (borrowedAmountToExit != type(uint256).max && borrowedAmount - borrowedAmountToExit < minDepositAmount)
            revert RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW();
        if (borrowedAmountToExit < minDepositAmount) revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW();
    }

    /**
     * @notice Logic for preparing an exit before reallocating the borrowed amount
     * @dev borrowedAmountToExit set to type(uint256).max means a full exit
     * @dev partial exits are only possible for fully matched positions
     * @dev any partially matched position can be detached to result in being fully matched
     * @dev exits resulting in substracting withdrawn amounts, amounts are rounded down to prevent underflows
     * @param tick Target tick
     * @param position Target position
     * @param borrowedAmountToExit Requested borrowed amount to exit
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @return futureValueOfBorrowedAmount Expected end of loan value of the borrowed part of the position
     * @return realizedInterests Interests accrued by the position until the exit
     * @return borrowedAmount Borrowed part of the position to be exited
     * @return unborrowedAmount Unborrowed part of the position to be withdrawn
     */
    function prepareExit(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        uint256 borrowedAmountToExit,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan
    )
        external
        returns (
            uint256 futureValueOfBorrowedAmount,
            uint256 realizedInterests,
            uint256 borrowedAmount,
            uint256 unborrowedAmount
        )
    {
        (unborrowedAmount, borrowedAmount) = PositionHelpers.getPositionRepartition(
            tick,
            position,
            referenceLoan,
            currentLoan
        );

        // scale down all amounts in case of partial exit
        bool isFullExit = borrowedAmountToExit == type(uint256).max;
        if (isFullExit) borrowedAmountToExit = borrowedAmount;
        // @dev since exit proportion is by construction less than one
        // it is scaled up to avoid imprecisions when chaining operations
        uint256 exitProportion = RAY.mul(borrowedAmountToExit).divUp(borrowedAmount);
        borrowedAmount = borrowedAmount.mulDown(exitProportion, RAY);

        // get position values
        (
            uint256 currentPositionValue,
            uint256 startOfLoanPositionValue,
            uint256 endOfLoanPositionValue
        ) = PositionHelpers.getPositionValues(tick, position, referenceLoan, currentLoan, exitProportion);
        realizedInterests = currentPositionValue - startOfLoanPositionValue;
        futureValueOfBorrowedAmount = (endOfLoanPositionValue - realizedInterests - unborrowedAmount);
        preparePositionExit(
            tick,
            position,
            currentLoan,
            referenceLoan,
            startOfLoanPositionValue,
            currentPositionValue,
            endOfLoanPositionValue,
            borrowedAmount,
            unborrowedAmount,
            exitProportion,
            isFullExit
        );
    }

    /**
     * @notice Logic for preparing an exit at the position level
     * @dev Convenience method to prevent stack too deep errors
     * @param tick Target tick
     * @param position Target position
     * @param currentLoan Current loan information
     * @param referenceLoan Either first loan or detach loan of the position
     * @param startOfLoanPositionValue Value of the position at the beginning of the loan
     * @param currentPositionValue Current value of the position
     * @param endOfLoanPositionValue Value of the position at the end of the loan
     * @param borrowedAmount Borrowed amount of the position
     * @param unborrowedAmount Unborrowed amount of the position
     * @param exitProportion Proportion of the position to be withdrawn, used for partial exits
     * @param isFullExit Boolean indicating if the current action is a full or a partial exit
     */
    function preparePositionExit(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage currentLoan,
        DataTypes.Loan storage referenceLoan,
        uint256 startOfLoanPositionValue,
        uint256 currentPositionValue,
        uint256 endOfLoanPositionValue,
        uint256 borrowedAmount,
        uint256 unborrowedAmount,
        uint256 exitProportion,
        bool isFullExit
    ) public {
        // register the exit for detached position
        if (position.detached.borrowed > 0 && (position.detachLoanId == currentLoan.id)) {
            prepareDetachedPositionExit(tick, position, endOfLoanPositionValue, exitProportion, isFullExit);
        }
        // register the exit for base epoch
        else if (
            PositionHelpers.getPositionEpochId(tick, position) <= tick.tickLoanData[tick.latestLoanId].loanStartEpochId
        ) {
            prepareBaseEpochPositionExit(
                tick,
                position,
                referenceLoan,
                borrowedAmount,
                unborrowedAmount,
                exitProportion,
                isFullExit
            );
        }
        // register the exit for new epochs
        else {
            prepareNewEpochPositionExit(
                tick,
                position,
                currentLoan,
                startOfLoanPositionValue,
                currentPositionValue,
                endOfLoanPositionValue,
                borrowedAmount,
                unborrowedAmount,
                isFullExit
            );
        }
    }

    /**
     * @notice Reconfigure the exit of a base epoch position
     * @dev exits resulting in substracting withdrawn amounts, amounts are rounded down to prevent
     * @param tick Target tick
     * @param position Target position
     * @param exitProportion Proportion of the position to be withdrawn, used for partial exits
     * @param isFullExit Is the current action a full or a partial exit
     */
    function prepareDetachedPositionExit(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        uint256 endOfLoanPositionValue,
        uint256 exitProportion,
        bool isFullExit
    ) public {
        uint256 scaledWithdrawnAmount = position.detached.borrowed.mulDown(exitProportion, RAY);
        safeSubstractDetachedAmounts({
            tick: tick,
            shouldDecreasePositionCount: isFullExit,
            borrowedAmountToWithdraw: scaledWithdrawnAmount,
            toBeAdjustedAmountToWithdraw: endOfLoanPositionValue
        });

        if (!isFullExit) {
            position.detached.borrowed -= scaledWithdrawnAmount;
            position.detached.expectedAccruals -= position.detached.expectedAccruals.mulDown(exitProportion, RAY);
        }
    }

    /**
     * @notice Reconfigure the exit of a base epoch position
     * @dev exits resulting in substracting withdrawn amounts, amounts are rounded down to prevent
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param borrowedAmount Borrowed amount of the position
     * @param unborrowedAmount Unborrowed amount of the position
     * @param exitProportion Proportion of the position to be withdrawn, used for partial exits
     * @param isFullExit Is the current action a full or a partial exit
     */
    function prepareBaseEpochPositionExit(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        uint256 borrowedAmount,
        uint256 unborrowedAmount,
        uint256 exitProportion,
        bool isFullExit
    ) public {
        uint256 adjustedAmountToExit = PositionHelpers.getAdjustedAmount(tick, position, referenceLoan).mulDown(
            exitProportion,
            RAY
        );
        safeSubstractBaseEpochAmounts({
            tick: tick,
            shouldDecreasePositionCount: isFullExit,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            adjustedDepositsAmountToWithdraw: adjustedAmountToExit,
            adjustedOptedOutAmountToWithdraw: 0
        });

        if (!isFullExit) {
            uint256 positionEpochId = PositionHelpers.getPositionEpochId(tick, position);
            uint256 equivalentYieldFactor = PositionHelpers.getEquivalentYieldFactor(
                tick,
                tick.epochs[positionEpochId],
                referenceLoan,
                position.rate
            );
            uint256 loanStartEpochId = tick.tickLoanData[tick.latestLoanId].loanStartEpochId;
            uint256 precedingLoanId = tick.epochs[loanStartEpochId].precedingLoanId;
            uint256 precedingLoanYieldFactor = tick.tickLoanData[precedingLoanId].endOfLoanYieldFactor;
            position.baseDeposit -= borrowedAmount.mulDown(equivalentYieldFactor, RAY).divDown(
                precedingLoanYieldFactor,
                RAY
            );
        }
    }

    /**
     * @notice Reconfigure the exit of a new epoch position
     * @dev exits resulting in substracting withdrawn amounts, amounts are rounded down to prevent
     * @param tick Target tick
     * @param position Target position
     * @param currentLoan Current loan information
     * @param startOfLoanPositionValue Value of the position at the start of the loan
     * @param currentPositionValue Current value of the position
     * @param endOfLoanPositionValue Value of the position at the end of the loan
     * @param borrowedAmount Borrowed amount of the position
     * @param unborrowedAmount Unborrowed amount of the position
     * @param isFullExit Is the current action a full or a partial exit
     */
    function prepareNewEpochPositionExit(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage currentLoan,
        uint256 startOfLoanPositionValue,
        uint256 currentPositionValue,
        uint256 endOfLoanPositionValue,
        uint256 borrowedAmount,
        uint256 unborrowedAmount,
        bool isFullExit
    ) public {
        uint256 toBeAdjustedAmountToWithdraw = currentPositionValue +
            AccrualsHelpers.accrualsForDown(borrowedAmount, currentLoan.maturity - block.timestamp, position.rate);
        safeSubstractNewEpochsAmounts({
            tick: tick,
            shouldDecreasePositionCount: isFullExit,
            borrowedAmountToWithdraw: borrowedAmount,
            availableAmountToWithdraw: unborrowedAmount,
            toBeAdjustedAmountToWithdraw: toBeAdjustedAmountToWithdraw,
            optedOutAmountToWithdraw: 0
        });

        safeSubstractEpochStruct({
            tick: tick,
            epochId: PositionHelpers.getPositionEpochId(tick, position),
            shouldDecreasePositionCount: isFullExit,
            borrowedAmountToWithdraw: borrowedAmount,
            depositedAmountToWithdraw: startOfLoanPositionValue,
            accrualsToWithdraw: endOfLoanPositionValue - startOfLoanPositionValue
        });

        if (!isFullExit) position.baseDeposit -= borrowedAmount;
    }

    /*//////////////////////////////////////////////////////////////
                            EXIT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Exit logic, loop over order book to swap the debt with remaining positions
     * @param ticks Ticks mapping of the pool
     * @param currentLoan Current loan information
     * @param futureValueOfBorrowedAmount End of loan value to borrow against the current order book
     * @param realizedInterestsOfExitPosition Value of exiting position accruals to advance during the exit
     * @param minRate Minimum interest rate of a tick
     * @param maxRate Maximum interest rate of a tick
     * @param spacing Interest rate difference between two ticks
     * @return totalBorrowedFromTicks Actual equivalent amount borrowed against the order book as a consequence of the exit
     * @return totalAccrualsInterests Total amount of interests the advanced accruals will accumulate during the remaining loan time
     */
    function exit(
        mapping(uint256 => DataTypes.Tick) storage ticks,
        DataTypes.Loan storage currentLoan,
        uint256 futureValueOfBorrowedAmount,
        uint256 realizedInterestsOfExitPosition,
        uint256 minRate,
        uint256 maxRate,
        uint256 spacing
    ) external returns (uint256 totalBorrowedFromTicks, uint256 totalAccrualsInterests) {
        // swap the debt to exit with other ticks' available liquidity
        uint256 rate = minRate;
        totalBorrowedFromTicks = realizedInterestsOfExitPosition;
        while (futureValueOfBorrowedAmount > 0 && rate <= maxRate) {
            if (ticks[rate].baseEpochsAmounts.available > 0 || ticks[rate].newEpochsAmounts.available > 0) {
                (
                    uint256 tickBorrowed,
                    uint256 tickAllocatedAccruals,
                    uint256 tickAllocatedAccrualsInterests,
                    uint256 tickAllocatedFutureValueOfBorrowedAmount
                ) = exitForTick(
                        ticks[rate],
                        currentLoan,
                        futureValueOfBorrowedAmount,
                        realizedInterestsOfExitPosition,
                        rate
                    );

                // register accumulated amounts
                totalBorrowedFromTicks += tickBorrowed;
                totalAccrualsInterests += tickAllocatedAccrualsInterests;

                // register data for next iteration
                if (tickAllocatedFutureValueOfBorrowedAmount > futureValueOfBorrowedAmount) {
                    futureValueOfBorrowedAmount = 0;
                } else {
                    futureValueOfBorrowedAmount -= tickAllocatedFutureValueOfBorrowedAmount;
                }
                realizedInterestsOfExitPosition -= tickAllocatedAccruals;

                emit ExitedAmountRedistributedInTick(rate, tickBorrowed + tickAllocatedAccruals);
            }
            rate += spacing;
        }

        if (futureValueOfBorrowedAmount > 0) revert RevolvingCreditLineErrors.RCL_NO_LIQUIDITY();
    }

    /**
     * @notice Redistributes the amount to be exited on the order book
     * @dev Logic is similar to a borrow, with the exception that we optimise for end of position value
     * @dev Since the repaid amount must be the same at the end of loan, the borrowed amount can vary depending on the rate of the receiving tick
     * @dev Accruals realized by the exited position are counted as borrowed amount, they will be repaid at the end of the loan
     * @dev Positions that advance realized accruals also claim the accruals that are missed due to that actions, these are basically advances accruals accruals
     * @dev To prevent remaining amount from accumulating, output tick borrowed end of loan value, which will be substracted from remaining amount
     * For further iterations, is rounded up in toEndOfLoanValue, which is different from the rounding logic throughout the rest of the codebase. For the same
     * reasons, tick to borrow equivalent amount is rounded down in toTickCurrentValue
     * @param tick Target tick
     * @param currentLoan Current loan information
     * @param futureValueOfBorrowedAmount Expected end of loan value of the exited borrowed amount
     * @param futureValueOfBorrowedAmount Remaining amount of realized accruals left to be allocated to the order book
     * @param rate Rate of the exiting tick
     * @return tickBorrowed Amount borrowed from the tick
     * @return tickAllocatedAccruals Amount of accruals allocated to the tick
     * @return tickAllocatedAccrualsInterests Expected amount of accruals of the allocated accruals
     * @return tickBorrowedFutureValueExitTick End of loan value of the amount borrowed in the tick
     */
    function exitForTick(
        DataTypes.Tick storage tick,
        DataTypes.Loan storage currentLoan,
        uint256 futureValueOfBorrowedAmount,
        uint256 realizedInterestsOfExitPosition,
        uint256 rate
    )
        private
        returns (
            uint256 tickBorrowed,
            uint256 tickAllocatedAccruals,
            uint256 tickAllocatedAccrualsInterests,
            uint256 tickBorrowedFutureValueExitTick
        )
    {
        uint256 totalToBorrowFromTick = toTickCurrentValue(futureValueOfBorrowedAmount, currentLoan.maturity, rate);

        (tickBorrowed, tickAllocatedAccruals, tickAllocatedAccrualsInterests) = BorrowerLogic.borrowForTick(
            tick,
            currentLoan,
            DataTypes.BorrowInput({
                totalAmountToBorrow: totalToBorrowFromTick,
                totalAccrualsToAllocate: realizedInterestsOfExitPosition,
                rate: rate
            })
        );

        tickBorrowedFutureValueExitTick = toEndOfLoanValue(tickBorrowed, currentLoan.maturity, rate);
    }

    /*//////////////////////////////////////////////////////////////
                            RECONFIGURE
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation logic for position reconfigure
     * @param tick Target tick
     * @param position Target position
     * @param referenceLoan Either first loan or detach loan of the position
     * @param currentLoan Current loan information
     * @param amount Amount to reconfigure for next loan
     * @param minDepositAmount Minimum amount a position can hold in the protocol
     */
    function validateReconfigure(
        DataTypes.Tick storage tick,
        DataTypes.Position storage position,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage currentLoan,
        uint256 amount,
        uint256 minDepositAmount
    ) external view {
        if (position.optOutLoanId > 0) revert RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT();
        (, uint256 borrowedAmount) = PositionHelpers.getPositionRepartition(tick, position, referenceLoan, currentLoan);
        if (borrowedAmount == 0) revert RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED();
        if (block.timestamp > currentLoan.maturity) revert RevolvingCreditLineErrors.RCL_MATURITY_PASSED();
        if (amount < minDepositAmount) revert RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW();
        if (borrowedAmount - amount < minDepositAmount) revert RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW();
    }

    /*//////////////////////////////////////////////////////////////
                            UTILS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Util to calculate the equivalent current value of an amount for a tick depending on its end of loan value
     * @dev Result in rounded up to prevent NO_LIQUIDITY error, see exit function for more context
     * @param endOfLoanValue Address of the fees controller
     * @param currentMaturity Maturity of the current loan
     * @param rate Rate of the target tick
     * @return tickCurrentValue Equivalent current value for the target tick
     */
    function toTickCurrentValue(
        uint256 endOfLoanValue,
        uint256 currentMaturity,
        uint256 rate
    ) private view returns (uint256 tickCurrentValue) {
        uint256 currentValueToEndOfLoanMultiplier = RAY +
            AccrualsHelpers.accrualsForDown(RAY, currentMaturity - block.timestamp, rate);
        tickCurrentValue = endOfLoanValue.divUp(currentValueToEndOfLoanMultiplier, RAY);
    }

    /**
     * @notice Util to calculate the end loan value of an amount for a tick depending on its current value
     * @dev Result in rounded up, see exit function for more context
     * @param tickCurrentValue Current value of the amount
     * @param currentMaturity Maturity of the current loan
     * @param rate Rate of the target tick
     * @return endOfLoanValue Value of the amount at the end of the loan
     */
    function toEndOfLoanValue(
        uint256 tickCurrentValue,
        uint256 currentMaturity,
        uint256 rate
    ) private view returns (uint256 endOfLoanValue) {
        uint256 currentValueToEndOfLoanMultiplier = RAY +
            AccrualsHelpers.accrualsForUp(RAY, currentMaturity - block.timestamp, rate);
        endOfLoanValue = tickCurrentValue.mulUp(currentValueToEndOfLoanMultiplier, RAY);
    }

    /**
     * @notice Substracts amounts from base epoch amounts structs, zero it if there are no positions left
     * @param tick Target tick
     * @param shouldDecreasePositionCount Boolean indicating if the number of positions in base epoch should be decreased
     * @param borrowedAmountToWithdraw Borrowed amount to be withdrawn in the operation
     * @param availableAmountToWithdraw Available amount to be withdrawn in the operation
     * @param adjustedDepositsAmountToWithdraw Adjusted deposits amount to be withdrawn in the operation
     * @param adjustedOptedOutAmountToWithdraw Adjusted opted out amount to be withdrawn in the operation
     */
    function safeSubstractBaseEpochAmounts(
        DataTypes.Tick storage tick,
        bool shouldDecreasePositionCount,
        uint256 borrowedAmountToWithdraw,
        uint256 availableAmountToWithdraw,
        uint256 adjustedDepositsAmountToWithdraw,
        uint256 adjustedOptedOutAmountToWithdraw
    ) private {
        if (shouldDecreasePositionCount) tick.baseEpochsAmounts.positionsCount--;
        if (tick.baseEpochsAmounts.positionsCount == 0) {
            delete tick.baseEpochsAmounts;
        } else {
            tick.baseEpochsAmounts.borrowed = borrowedAmountToWithdraw > tick.baseEpochsAmounts.borrowed
                ? 0
                : tick.baseEpochsAmounts.borrowed - borrowedAmountToWithdraw;
            tick.baseEpochsAmounts.available = availableAmountToWithdraw > tick.baseEpochsAmounts.available
                ? 0
                : tick.baseEpochsAmounts.available - availableAmountToWithdraw;
            tick.baseEpochsAmounts.adjustedDeposits = adjustedDepositsAmountToWithdraw >
                tick.baseEpochsAmounts.adjustedDeposits
                ? 0
                : tick.baseEpochsAmounts.adjustedDeposits - adjustedDepositsAmountToWithdraw;
            tick.baseEpochsAmounts.adjustedOptedOut = adjustedOptedOutAmountToWithdraw >
                tick.baseEpochsAmounts.adjustedOptedOut
                ? 0
                : tick.baseEpochsAmounts.adjustedOptedOut - adjustedOptedOutAmountToWithdraw;
        }
    }

    /**
     * @notice Substracts amounts from new epochs amounts structs, zero it if there are no positions left
     * @param tick Target tick
     * @param shouldDecreasePositionCount Boolean indicating if the number of positions in base epoch should be decreased
     * @param borrowedAmountToWithdraw Borrowed amount to be withdrawn in the operation
     * @param availableAmountToWithdraw Available amount to be withdrawn in the operation
     * @param toBeAdjustedAmountToWithdraw Amount to be adjusted to be withdrawn in the operation
     * @param optedOutAmountToWithdraw Amount opted out to be withdrawn in the operation
     */
    function safeSubstractNewEpochsAmounts(
        DataTypes.Tick storage tick,
        bool shouldDecreasePositionCount,
        uint256 borrowedAmountToWithdraw,
        uint256 availableAmountToWithdraw,
        uint256 toBeAdjustedAmountToWithdraw,
        uint256 optedOutAmountToWithdraw
    ) private {
        if (shouldDecreasePositionCount) tick.newEpochsAmounts.positionsCount--;
        if (tick.newEpochsAmounts.positionsCount == 0) {
            delete tick.newEpochsAmounts;
        } else {
            // @dev because amounts to be withdrawn are calculated at several points in time,
            // sometimes precisions issues can add up and cause underflows, hence the conditions below
            tick.newEpochsAmounts.borrowed = borrowedAmountToWithdraw > tick.newEpochsAmounts.borrowed
                ? 0
                : tick.newEpochsAmounts.borrowed - borrowedAmountToWithdraw;
            tick.newEpochsAmounts.available = availableAmountToWithdraw > tick.newEpochsAmounts.available
                ? 0
                : tick.newEpochsAmounts.available - availableAmountToWithdraw;
            tick.newEpochsAmounts.toBeAdjusted = toBeAdjustedAmountToWithdraw > tick.newEpochsAmounts.toBeAdjusted
                ? 0
                : tick.newEpochsAmounts.toBeAdjusted - toBeAdjustedAmountToWithdraw;
            tick.newEpochsAmounts.optedOut = optedOutAmountToWithdraw > tick.newEpochsAmounts.optedOut
                ? 0
                : tick.newEpochsAmounts.optedOut - optedOutAmountToWithdraw;
        }
    }

    /**
     * @notice Substracts amounts from epoch structs, zero it if there are no positions left
     * @param tick Target tick
     * @param epochId Id of the target epoch
     * @param shouldDecreasePositionCount Boolean indicating if the number of positions in base epoch should be decreased
     * @param borrowedAmountToWithdraw Borrowed amount to be withdrawn in the operation
     * @param depositedAmountToWithdraw Deposited amount to be withdrawn in the operation
     * @param accrualsToWithdraw Accruals to be withdrawn in the operation
     */
    function safeSubstractEpochStruct(
        DataTypes.Tick storage tick,
        uint256 epochId,
        bool shouldDecreasePositionCount,
        uint256 borrowedAmountToWithdraw,
        uint256 depositedAmountToWithdraw,
        uint256 accrualsToWithdraw
    ) private {
        DataTypes.Epoch storage epoch = tick.epochs[epochId];
        if (shouldDecreasePositionCount) epoch.positionsCount--;
        if (epoch.positionsCount == 0) {
            epoch.borrowed = 0;
            epoch.deposited = 0;
            epoch.accruals = 0;
        } else {
            epoch.borrowed = borrowedAmountToWithdraw > epoch.borrowed ? 0 : epoch.borrowed - borrowedAmountToWithdraw;
            epoch.deposited = depositedAmountToWithdraw > epoch.deposited
                ? 0
                : epoch.deposited - depositedAmountToWithdraw;
            epoch.accruals = accrualsToWithdraw > epoch.accruals ? 0 : epoch.accruals - accrualsToWithdraw;
        }
    }

    /**
     * @notice Substracts amounts from detached amounts structs, zero it if there are no positions left
     * @param tick Target tick
     * @param shouldDecreasePositionCount Boolean indicating if the number of positions in base epoch should be decreased
     * @param borrowedAmountToWithdraw Borrowed amount to be withdrawn in the operation
     * @param toBeAdjustedAmountToWithdraw Amount to be adjusted to be withdrawn in the operation
     */
    function safeSubstractDetachedAmounts(
        DataTypes.Tick storage tick,
        bool shouldDecreasePositionCount,
        uint256 borrowedAmountToWithdraw,
        uint256 toBeAdjustedAmountToWithdraw
    ) private {
        if (shouldDecreasePositionCount) tick.detachedAmounts.positionsCount--;
        if (tick.detachedAmounts.positionsCount == 0) {
            delete tick.detachedAmounts;
        } else {
            tick.detachedAmounts.borrowed = borrowedAmountToWithdraw > tick.detachedAmounts.borrowed
                ? 0
                : tick.detachedAmounts.borrowed - borrowedAmountToWithdraw;
            tick.detachedAmounts.toBeAdjusted = toBeAdjustedAmountToWithdraw > tick.detachedAmounts.toBeAdjusted
                ? 0
                : tick.detachedAmounts.toBeAdjusted - toBeAdjustedAmountToWithdraw;
        }
    }
}
