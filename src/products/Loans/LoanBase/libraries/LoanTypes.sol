// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title PoolDataTypes library
 * @dev Defines the structs and enums related to the pool
 */
library LoanTypes {
    enum PoolPhase {
        INACTIVE,
        BOOK_BUILDING,
        ORIGINATION,
        ISSUED,
        REPAID,
        NON_STANDARD,
        CANCELLED
    }

    struct Tick {
        uint256 depositedAmount;
        uint256 borrowedAmount;
        uint256 repaidAmount;
        uint256 singlePaymentAmount;
        uint256 singlePaymentEarnings;
    }

    struct Position {
        uint256 depositedAmount;
        uint256 rate;
        uint256 depositBlockNumber;
        bool hasPartiallyWithdrawn;
        uint256 numberOfPaymentsWithdrawn;
    }
}
