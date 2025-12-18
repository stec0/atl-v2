// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title ILoanBorrower
 * @author Atlendis Labs
 * @notice Interface of the LoanBorrower module contract
 *         It exposes the available methods for permissioned borrowers.
 */
interface ILoanBorrower {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when a borrow has been made
     *         The transferred amount is given by borrowedAmount + cancellationFeeEscrow - borrowingFee
     * @param borrower Address of the borrower
     * @param borrowedAmount Borrowed amount
     * @param borrowingFee Borrowing fee
     * @param cancellationFeeEscrow Cancelation fee at borrow time
     */
    event Borrowed(
        address indexed borrower,
        uint256 borrowedAmount,
        uint256 borrowingFee,
        uint256 cancellationFeeEscrow
    );

    /**
     * @notice Emitted when a tick has been borrowed
     * @param rate Rate of the tick
     * @param borrowedAmount Borrowed amount in the tick
     * @param remainingAmountToBorrow Remaining amount to borrow
     * @param singleCouponPaymentAmount Amount of a single coupon payment
     * @param repaymentEarningsPart Part of earnings of the payment
     */
    event TickBorrowed(
        uint256 rate,
        uint256 borrowedAmount,
        uint256 remainingAmountToBorrow,
        uint256 singleCouponPaymentAmount,
        uint256 repaymentEarningsPart
    );

    /**
     * @notice Emitted when a tick has been repaid
     * @param rate Rate of the tick
     * @param repaidAmount Repaid amount that goes to the tick
     * @param fees Amount of fee taken
     */
    event TickRepaid(uint256 rate, uint256 repaidAmount, uint256 fees);

    /**
     * @notice Emitted when a payment has been made
     * @param borrower Address of the borrower
     * @param numberOfPaymentsMade Total number of payments made during the action
     * @param paidAmount Total amount of all payments made during the action
     * @param repayFee Amount of fee taken
     */
    event PaymentMade(address indexed borrower, uint256 numberOfPaymentsMade, uint256 paidAmount, uint256 repayFee);

    /**
     * @notice Emitted when a loan has been repaid
     *         Total paid amount by borrower is given by repaidAmount + atlendisFee
     * @param borrower Address of the borrower
     * @param repaidAmount Repaid amount
     * @param repayFee Amount of fee taken
     */
    event PrincipalRepaid(address indexed borrower, uint256 repaidAmount, uint256 repayFee);

    /**
     * @notice Emitted when the remaining cancellation fee has been withdrawn
     * @param amount Withdrawn remaining cancellation fee amount
     */
    event EscrowWithdrawn(address indexed contractAddress, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Retrieve the current maturity
     * @return maturity The current maturity
     */
    function getMaturity() external view returns (uint256 maturity);

    /**
     * @notice Enable the book building phase by depositing in escrow the cancellation fee amount of tokens
     *
     * Emits a {BookBuildingPhaseEnabled} event
     */
    function enableBookBuildingPhase() external;

    /**
     * @notice Withdraw the remaining escrow
     * @param to Address to which the remaining escrow amount is transferred
     *
     * Emits a {EscrowWithdrawn} event
     */
    function withdrawRemainingEscrow(address to) external;

    /**
     * @notice Borrow against the order book state
     * @param amount Amount to borrow
     * @param to Address to which the loaned amount is transferred
     *
     * Emits a {Borrowed} event
     */
    function borrow(uint256 amount, address to) external;

    /**
     * @notice Repay an ongoing loan
     * @dev Depending on the loan type, repayment can be only principal or both principal and interests
     */
    function repay() external;
}
