// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/non-standard-repayment/INonStandardRepaymentModule.sol';
import './../libraries/LoanTypes.sol';
import './../libraries/LoanErrors.sol';
import './../interfaces/ILoanGovernance.sol';
import './../libraries/LoanLogic.sol';
import './LoanState.sol';

/**
 * @title LoanGovernance
 * @author Atlendis Labs
 * @notice Implementation of the ILoanGovernance
 *         Governance module of the Loan products
 */
abstract contract LoanGovernance is ILoanGovernance, LoanState {
    /*//////////////////////////////////////////////////////////////
                              LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using LoanTimelockLogic for LoanTimelock;

    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 public constant NON_STANDARD_MIN_TIMELOCK_DELAY = 7 days;

    /*//////////////////////////////////////////////////////////////
                        EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/
    /**
     * @inheritdoc ILoanGovernance
     */
    function enableOriginationPhase() external onlyGovernance onlyInPhase(LoanTypes.PoolPhase.BOOK_BUILDING) {
        if (block.timestamp <= BOOK_BUILDING_PHASE_START_TIMESTAMP + BOOK_BUILDING_PERIOD_DURATION) {
            revert LoanErrors.LOAN_BOOK_BUILDING_TIME_NOT_OVER();
        }
        poolPhase = LoanTypes.PoolPhase.ORIGINATION;
        ORIGINATION_PHASE_START_TIMESTAMP = block.timestamp;
        emit OriginationPhaseEnabled(address(this));
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function cancelLoan(
        bool redistributeCancelFee
    ) external onlyGovernance onlyInPhase(LoanTypes.PoolPhase.ORIGINATION) {
        if (block.timestamp < ORIGINATION_PHASE_START_TIMESTAMP + ORIGINATION_PERIOD_DURATION) {
            revert LoanErrors.LOAN_ORIGINATION_PERIOD_STILL_ACTIVE();
        }
        uint256 remainingEscrow = cancellationFeeEscrow;
        for (
            uint256 currentInterestRate = MIN_RATE;
            currentInterestRate <= MAX_RATE;
            currentInterestRate += RATE_SPACING
        ) {
            LoanTypes.Tick storage tick = ticks[currentInterestRate];
            uint256 cancelFeeForTick = LoanLogic.repayCancelFeeForTick(
                tick,
                CANCELLATION_FEE_PC,
                remainingEscrow,
                redistributeCancelFee && (deposits >= MIN_ORIGINATION_AMOUNT)
            );
            if (cancelFeeForTick > 0) {
                emit CancelFeeDistributedInTick(currentInterestRate, cancelFeeForTick);
            }
            remainingEscrow -= cancelFeeForTick;
        }
        cancellationFeeEscrow = remainingEscrow;
        poolPhase = LoanTypes.PoolPhase.CANCELLED;

        emit LoanOriginationCancelled(address(this), remainingEscrow);
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function withdrawFees() external onlyGovernance {
        uint256 dueFees = FEES_CONTROLLER.getDueFees(address(TOKEN));

        FundsTransfer.approveFees(TOKEN, FEES_CONTROLLER, dueFees);
        FEES_CONTROLLER.pullDueFees(address(TOKEN));

        emit FeesWithdrawn(dueFees);
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function setFeesController(
        ICentralFeesController feesController
    ) external onlyGovernance onlyInPhase(LoanTypes.PoolPhase.BOOK_BUILDING) {
        address managedPool = feesController.getManagedPool();
        if (managedPool != address(this)) revert LoanErrors.LOAN_INVALID_FEES_CONTROLLER_MANAGED_POOL();
        FEES_CONTROLLER = feesController;
        emit FeesControllerSet(address(feesController));
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function startNonStandardProcedure(address recipient, uint256 delay) external onlyGovernance {
        if (delay < NON_STANDARD_MIN_TIMELOCK_DELAY) revert TIMELOCK_DELAY_TOO_SMALL();

        timelock.initiate({delay: delay, recipient: recipient});

        emit NonStandardProcedureStarted(recipient, delay);
    }

    /**
     * @inheritdoc ITimelock
     */
    function executeTimelock() external onlyGovernance {
        timelock.execute();

        uint256 withdrawnAmount = CUSTODIAN.withdrawAllDeposits(timelock.recipient);
        poolPhase = LoanTypes.PoolPhase.NON_STANDARD;

        emit TimelockExecuted(withdrawnAmount);
    }

    /**
     * @inheritdoc ITimelock
     */
    function cancelTimelock() external onlyGovernance {
        timelock.cancel();
        emit TimelockCancelled();
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function getTimelock() external view returns (LoanTimelock memory) {
        return timelock;
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function updateMinDepositAmount(uint256 amount) external onlyGovernance {
        minDepositAmount = amount;
        emit MinDepositAmountUpdated(amount);
    }

    /**
     * @inheritdoc ILoanGovernance
     */
    function toggleEarlyRepayEnabled() external onlyGovernance {
        earlyRepayEnabled = !earlyRepayEnabled;
        emit EarlyRepayEnabled(earlyRepayEnabled);
    }
}
