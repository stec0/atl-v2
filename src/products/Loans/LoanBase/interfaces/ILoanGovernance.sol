// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/fees/interfaces/ICentralFeesController.sol';
import '../../../../common/non-standard-repayment/INonStandardRepaymentModule.sol';
import '../../../../interfaces/ITimelock.sol';
import '../libraries/LoanTimelockLogic.sol';

/**
 * @title ILoanGovernance
 * @author Atlendis Labs
 * @notice Interface of the Loan Governance module contract
 *         It is in charge of the governance part of the contract
 *         In details:
 *           - manage borrowers,
 *           - enable origination phase,
 *           - able to cancel loan or default.
 *          Extended by the LoanBase contract
 */
interface ILoanGovernance is ITimelock {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when the origination phase has started
     * @param contractAddress Address of the contract
     */
    event OriginationPhaseEnabled(address contractAddress);

    /**
     * @notice Cancel the loan and consume the escrow in fees
     * @param contractAddress Address of the contract
     * @param remainingEscrow Remaining amount in escrow after fees distribution
     */
    event LoanOriginationCancelled(address contractAddress, uint256 remainingEscrow);

    /**
     * @notice Emitted when part of the cancellation fee is distributed in a tick
     * @param rate Rate of the tick
     * @param cancellationFee Amount of fee distributed in tick
     */
    event CancelFeeDistributedInTick(uint256 rate, uint256 cancellationFee);

    /**
     * @notice Emitted when fees are withdrawn to the fees controller
     * @param fees Amount of fees withdrawn to the fees controller
     */
    event FeesWithdrawn(uint256 fees);

    /**
     * @notice Emitted when the fees controller is set
     * @param feesController Address of the fees controller
     */
    event FeesControllerSet(address feesController);

    /**
     * @notice Emitted when a non standard repayment procedure is started
     * @param nonStandardRepaymentModule Address of the non standard repayment module contract
     * @param delay Timelock delay
     */
    event NonStandardRepaymentProcedureStarted(address nonStandardRepaymentModule, uint256 delay);

    /**
     * @notice Emitted when a rescue procedure has started
     * @param recipient Recipient address of the withdrawable funds
     * @param delay Timelock delay
     */
    event RescueProcedureStarted(address recipient, uint256 delay);

    /**
     * @notice Emitted when the minimum deposit amount has been updated
     * @param minDepositAmount Updated value of the minimum deposit amount
     */
    event MinDepositAmountUpdated(uint256 minDepositAmount);

    /**
     * @notice Emitted when the the earlyRepayEnabled is toggled
     */
    event EarlyRepayEnabled(bool earlyRepayEnabled);

    /**
     * @notice Emitted when a non standard case mitigation procedure has started
     * @param recipient Recipient address of the unborrowed funds
     * @param delay Timelock delay
     */
    event NonStandardProcedureStarted(address recipient, uint256 delay);

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Enable the origination phase
     *
     * Emits a {OriginationPhaseEnabled} event
     */
    function enableOriginationPhase() external;

    /**
     * @notice Cancel the loan
     * @param redistributeCancelFee Boolean deciding whether the cancel fees gets redistributed to lenders or not
     *
     * Emits a {LoanOriginationCancelled} event
     */
    function cancelLoan(bool redistributeCancelFee) external;

    /**
     * @notice Withdraw fees to the fees controller
     *
     * Emits a {FeesWithdrawn} event
     */
    function withdrawFees() external;

    /**
     * @notice Set the fees controller contract address
     * @param feesController Address of the fees controller
     *
     * Emits a {FeesControllerSet} event
     */
    function setFeesController(ICentralFeesController feesController) external;

    /**
     * @notice Update the minimum deposit amount
     * @param minDepositAmount New value of the minimum deposit amount
     *
     * Emits a {MinDepositAmountUpdated} event
     */
    function updateMinDepositAmount(uint256 minDepositAmount) external;

    /**
     * @notice Retrieve the current timelock
     * @return timelock The current timelock, may be empty
     */
    function getTimelock() external view returns (LoanTimelock memory timelock);

    /**
     * @notice Toggles earlyRepayEnabled
     * Emits a {EarlyRepayEnabled} event
     */
    function toggleEarlyRepayEnabled() external;

    /**
     * @notice Start a rescue procedure by initiating a timelock
     * @param recipient Address to which the funds will be sent
     * @param delay Timelock delay
     *
     * Emits a {NonStandardProcedureStarted} event
     */
    function startNonStandardProcedure(address recipient, uint256 delay) external;
}
