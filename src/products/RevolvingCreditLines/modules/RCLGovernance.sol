// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';

import '../../../common/non-standard-repayment/INonStandardRepaymentModule.sol';
import '../libraries/Errors.sol';
import './interfaces/IRCLGovernance.sol';
import './RCLState.sol';

/**
 * @title RCLGovernance
 * @author Atlendis Labs
 * @notice Implementation of the IRCLGovernance
 *         Governance module of the RCL product
 */
abstract contract RCLGovernance is IRCLGovernance, RCLState {
    /*//////////////////////////////////////////////////////////////
                              LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using RclTimelockLogic for RclTimelock;

    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 internal constant NON_STANDARD_MIN_TIMELOCK_DELAY = 7 days;
    uint256 internal constant ROLLOVER_MIN_TIMELOCK_DELAY = 1 days;
    RclTimelock private timelock;

    /*//////////////////////////////////////////////////////////////
                        POOL LIFECYCLE MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLGovernance
     */
    function toggleRolloverEnabled() external onlyGovernance {
        rolloverActive = !rolloverActive;
        emit RolloverEnabled(rolloverActive);
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function toggleEarlyRepayEnabled() external onlyGovernance {
        earlyRepayActive = !earlyRepayActive;
        emit EarlyRepayEnabled(earlyRepayActive);
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function toggleExitEnabled() external onlyGovernance {
        exitActive = !exitActive;
        emit ExitEnabled(exitActive);
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function togglePool() external onlyGovernance notInPhase(DataTypes.PoolPhase.NON_STANDARD) {
        if (poolPhase == DataTypes.PoolPhase.OPEN) {
            poolPhase = DataTypes.PoolPhase.CLOSED;
            emit Closed();
        } else {
            poolPhase = DataTypes.PoolPhase.OPEN;
            emit Opened();
        }
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function withdrawFees() external onlyGovernance {
        uint256 dueFees = FEES_CONTROLLER.getDueFees(address(TOKEN));

        FundsTransfer.approveFees(TOKEN, FEES_CONTROLLER, dueFees);
        FEES_CONTROLLER.pullDueFees(address(TOKEN));

        emit FeesWithdrawn(dueFees);
    }

    /*//////////////////////////////////////////////////////////////
                        POOL PARAMETERS MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLGovernance
     */
    function setFeesController(
        IFeesController feesController
    ) external onlyGovernance onlyInPhase(DataTypes.PoolPhase.OPEN) {
        address managedPool = feesController.getManagedPool();
        if (managedPool != address(this)) revert RevolvingCreditLineErrors.RCL_INVALID_FEES_CONTROLLER_MANAGED_POOL();
        FEES_CONTROLLER = feesController;
        emit FeesControllerSet(address(feesController));
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function setMinDepositAmount(uint256 amount) external onlyGovernance {
        if (amount == 0) revert RevolvingCreditLineErrors.RCL_WRONG_INPUT();
        minDepositAmount = amount;
        emit MinDepositAmountSet(amount);
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function setMaxBorrowableAmount(uint256 amount) external onlyGovernance {
        maxBorrowableAmount = amount;
        emit MaxBorrowableAmountSet(amount);
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function setFreezePeriod(uint256 _freezePeriod) external onlyGovernance {
        if (
            _freezePeriod > LOAN_DURATION ||
            (currentLoan.maturity > 0 &&
                block.timestamp > currentLoan.maturity - _freezePeriod - ROLLOVER_MIN_TIMELOCK_DELAY &&
                block.timestamp < currentLoan.maturity)
        ) revert RevolvingCreditLineErrors.RCL_WRONG_INPUT();

        if (currentLoan.maturity > 0 && block.timestamp > currentLoan.maturity) {
            freezePeriod = 0;
        } else {
            freezePeriod = _freezePeriod;
        }

        emit FreezePeriodSet(freezePeriod);
    }

    /*//////////////////////////////////////////////////////////////
                        NON STANDARD PROCEDURES
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLGovernance
     */
    function getTimelock() external view returns (RclTimelock memory) {
        return timelock;
    }

    /**
     * @inheritdoc IRCLGovernance
     */
    function startNonStandardProcedure(address recipient, uint256 delay) external onlyGovernance {
        if (delay < NON_STANDARD_MIN_TIMELOCK_DELAY) revert TIMELOCK_DELAY_TOO_SMALL();

        poolPhase = DataTypes.PoolPhase.CLOSED;
        timelock.initiate({delay: delay, recipient: recipient});

        emit NonStandardProcedureStarted(recipient, delay);
    }

    /**
     * @inheritdoc ITimelock
     */
    function executeTimelock() external onlyGovernance {
        timelock.execute();
        uint256 withdrawnAmount = CUSTODIAN.withdrawAllDeposits(timelock.recipient);
        currentLoan.nonStandardProcedureTimestamp = block.timestamp;
        poolPhase = DataTypes.PoolPhase.NON_STANDARD;

        emit TimelockExecuted(withdrawnAmount);
    }

    /**
     * @inheritdoc ITimelock
     */
    function cancelTimelock() external onlyGovernance {
        timelock.cancel();
        emit TimelockCancelled();
    }
}
