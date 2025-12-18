// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title IPayableLoan
 * @author Atlendis Labs
 */
interface IPayableLoan {
    /**
     * @notice Make a payment depending on the loan parameters and schedule
     */
    function makePaymentsDue() external;
}
