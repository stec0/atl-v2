// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title DataTypes library
 * @dev Defines the structs and enums used by the revolving credit line
 */
library DataTypes {
    struct BaseEpochsAmounts {
        uint256 adjustedDeposits;
        uint256 adjustedOptedOut;
        uint256 available;
        uint256 borrowed;
        uint256 positionsCount;
        uint256 reconfiguredPositionsCount;
    }

    struct NewEpochsAmounts {
        uint256 toBeAdjusted;
        uint256 available;
        uint256 borrowed;
        uint256 optedOut;
        uint256 reconfigured;
        uint256 positionsCount;
    }

    struct TickDetachedAmounts {
        uint256 toBeAdjusted;
        uint256 borrowed;
        uint256 positionsCount;
    }

    struct OptedOutDetachedAmounts {
        uint256 borrowed;
        uint256 endOfLoanValue;
    }

    struct Epoch {
        bool isBaseEpoch;
        uint256 borrowed;
        uint256 deposited;
        uint256 accruals;
        uint256 precedingLoanId;
        uint256 loanId;
        uint256 positionsCount;
    }

    struct Tick {
        uint256 yieldFactor;
        uint256 currentEpochId;
        uint256 latestLoanId;
        uint256 optedOutPositionsCount;
        BaseEpochsAmounts baseEpochsAmounts;
        NewEpochsAmounts newEpochsAmounts;
        TickDetachedAmounts detachedAmounts;
        OptedOutDetachedAmounts optedOutDetachedAmounts;
        // epoch id - > Epoch
        mapping(uint256 => Epoch) epochs;
        // loan id - > tick loan data
        mapping(uint256 => TickLoanData) tickLoanData;
    }

    struct TickLoanData {
        uint256 endOfLoanYieldFactor;
        uint256 loanStartEpochId;
    }

    struct Loan {
        uint256 id;
        uint256 maturity;
        uint256 nonStandardProcedureTimestamp;
        uint256 lateRepayTimeDelta;
        uint256 lateRepayFeeRate;
        uint256 earlyRepayTimeDelta;
        uint256 interestFeesRate;
    }

    enum PoolPhase {
        OPEN,
        CLOSED,
        NON_STANDARD
    }

    struct Position {
        uint256 baseDeposit;
        uint256 rate;
        uint256 epochId;
        uint256 creationTimestamp;
        uint256 optOutLoanId;
        uint256 detachLoanId;
        PositionDetachedAmounts detached;
        PositionReconfiguredData reconfigured;
    }

    struct PositionDetachedAmounts {
        uint256 borrowed;
        uint256 expectedAccruals;
    }

    struct PositionReconfiguredData {
        uint256 depositLoanId;
        uint256 reconfiguredAmount;
    }

    struct BorrowInput {
        uint256 totalAmountToBorrow;
        uint256 totalAccrualsToAllocate;
        uint256 rate;
    }
}
