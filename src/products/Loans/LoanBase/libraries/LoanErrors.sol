// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './LoanTypes.sol';

/**
 * @title LoanErrors
 * @author Atlendis Labs
 */
library LoanErrors {
    error LOAN_OUT_OF_BOUND_MIN_RATE(); // "Input rate is below min rate"
    error LOAN_OUT_OF_BOUND_MAX_RATE(); // "Input rate is above max rate"
    error LOAN_INVALID_RATE_SPACING(); // "Input rate is invalid with respect to rate spacing"

    error LOAN_ONLY_GOVERNANCE(); // "Operation restricted to governance only"
    error LOAN_ONLY_LENDER(); // "Operation restricted to lender only"
    error LOAN_ONLY_BORROWER(); // "Operation restricted to borrower only"
    error LOAN_ONLY_OPERATOR(); // "Operation restricted to operator only"

    error LOAN_INVALID_PHASE(); // "Phase is invalid for this operation"
    error LOAN_DEPOSIT_AMOUNT_TOO_LOW(); // "Deposit amount is too low"
    error LOAN_MGMT_ONLY_OWNER(); // "Only the owner of the position token can manage it (update rate, withdraw)";
    error LOAN_TIMELOCK(); // "Cannot withdraw or update rate in the same block as deposit";
    error LOAN_BOOK_BUILDING_TIME_NOT_OVER(); // "Book building time window is not over";
    error LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE(); // "Action only allowed during the book building phase";
    error LOAN_REPAY_TOO_EARLY(); // "Loan cannot be early repaid";
    error LOAN_EARLY_PARTIAL_REPAY_NOT_ALLOWED(); // "Partial repays are not allowed before maturity or during not allowed phases";
    error LOAN_NOT_ENOUGH_FUNDS_AVAILABLE(); // "Not enough funds available in pool"
    error LOAN_WITHDRAW_AMOUNT_TOO_LARGE(); // "Cannot withdraw more than the position amount"
    error LOAN_WITHDRAW_AMOUNT_TOO_LOW(); // "Cannot withdraw less than the min deposit amount"
    error LOAN_REMAINING_AMOUNT_TOO_LOW(); // "Remaining amount in position after withdraw is less than the minimum amount"
    error LOAN_WITHDRAWAL_NOT_AVAILABLE(); // "Withdrawal not possible"
    error LOAN_NO_LIQUIDITY(); // "Borrowing from an empty pool is not allowed"
    error LOAN_ORIGINATION_PHASE_EXPIRED(); // "Origination phase has expired"
    error LOAN_ORIGINATION_PERIOD_STILL_ACTIVE(); // "Origination period not expired yet"
    error LOAN_WRONG_INPUT(); // The specified input does not pass validation
    error LOAN_INSTALLMENTS_TOO_LOW(); // "Installment parameter too low"
    error LOAN_NO_PAYMENTS_DUE(); // "No payment is due"
    error LOAN_POSITIONS_NOT_EXIST(); // "Position does not exits";
    error LOAN_MATURITY_REACHED(); // "Loan maturity has been reached"
    error LOAN_BORROW_AMOUNT_OUT_OF_RANGE(); // "Borrow amount has to be between min and target origination"
    error LOAN_BORROW_AMOUNT_TOO_HIGH(); // "Cannot borrow more than the pool deposits"
    error LOAN_NO_FINAL_PAYMENT(); // "Cannot make final payment"
    error LOAN_ONLY_FINAL_PAYMENT(); // "Can only make final payment/payments"
    error LOAN_NO_CANCELLATION_FEE_TO_WITHDRAW(); // "No cancellation fee can be withdrawn"

    error LOAN_INVALID_FEES_CONTROLLER_MANAGED_POOL(); // "Managed pool of fees controller is not the instance one"
}
