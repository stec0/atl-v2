// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../libraries/TimeValue.sol';
import '../LoanBase/LoanBase.sol';

/**
 * @title BulletLoan
 * @author Atlendis Labs
 */
contract Bullet is LoanBase {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using LoanLogic for LoanTypes.Tick;
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor - pass parameters to modules
     * @param rolesManager Address of the roles manager
     * @param custodian Address of the custodian
     * @param feesController Address of the fees controller
     * @param ratesAmountsConfig Parameters-specific configurations
     * @param durationsConfig Parameters-specific configurations
     * @param name ERC721 name of the positions
     * @param symbol ERC721 symbol of the positions
     */
    constructor(
        address rolesManager,
        IPoolCustodian custodian,
        ICentralFeesController feesController,
        bytes memory ratesAmountsConfig,
        bytes memory durationsConfig,
        string memory name,
        string memory symbol
    )
        LoanLender(name, symbol)
        LoanState(rolesManager, custodian, feesController, ratesAmountsConfig, durationsConfig)
    {}

    /*//////////////////////////////////////////////////////////////
                        PUBLIC VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoan
     */
    function getPositionCurrentValue(uint256 positionId) external view override returns (uint256 positionCurrentValue) {
        /// @dev checks if position exists
        ownerOf(positionId);
        (uint256 withdrawable, uint256 borrowedAmount) = getPositionRepartition(positionId);
        uint256 referenceTimestamp = timelock.executedAt > 0 ? timelock.executedAt : block.timestamp;
        uint256 lateRepaymentThreshold = borrowTimestamp + LOAN_DURATION;
        uint256 timeDeltaIntoLoan = referenceTimestamp > lateRepaymentThreshold
            ? LOAN_DURATION
            : referenceTimestamp - borrowTimestamp;
        uint256 timeDeltaIntoLateRepayment = referenceTimestamp > lateRepaymentThreshold
            ? referenceTimestamp - lateRepaymentThreshold
            : 0;
        uint256 currentBorrowedAmount = borrowedAmount
            .div(TimeValue.getDiscountFactor(positions[positionId].rate, timeDeltaIntoLoan, ONE))
            .div(TimeValue.getDiscountFactor(LATE_REPAYMENT_FEE_RATE, timeDeltaIntoLateRepayment, ONE));

        positionCurrentValue = withdrawable + currentBorrowedAmount;
    }

    /**
     * @inheritdoc ILoan
     */
    function getPositionRepartition(
        uint256 positionId
    ) public view override returns (uint256 withdrawable, uint256 borrowedAmount) {
        /// @dev checks if position exists
        ownerOf(positionId);
        (withdrawable, borrowedAmount) = LoanLogic.getPositionRepartition(
            ticks[positions[positionId].rate],
            poolPhase,
            positions[positionId].depositedAmount,
            positions[positionId].hasPartiallyWithdrawn
        );
    }

    /**
     * @inheritdoc ILoan
     */
    function getCurrentAccruals() external view override returns (uint256 currentAccruals) {
        if (poolPhase == LoanTypes.PoolPhase.NON_STANDARD || poolPhase == LoanTypes.PoolPhase.ISSUED) {
            uint256 loanMaturity = borrowTimestamp + LOAN_DURATION;
            uint256 referenceTimestamp = timelock.executedAt > 0 ? timelock.executedAt : block.timestamp;
            uint256 timeUntilMaturity;
            if (loanMaturity > referenceTimestamp) {
                timeUntilMaturity = loanMaturity - referenceTimestamp;
            }

            uint256 currentInterestRate = MIN_RATE;
            while (currentInterestRate <= MAX_RATE) {
                LoanTypes.Tick storage tick = ticks[currentInterestRate];
                currentAccruals += (tick.borrowedAmount.div(
                    TimeValue.getDiscountFactor(currentInterestRate, LOAN_DURATION - timeUntilMaturity, ONE)
                ) - tick.borrowedAmount);
                if (referenceTimestamp > loanMaturity) {
                    currentAccruals += _getLateRepaymentAccruals(
                        tick.borrowedAmount,
                        referenceTimestamp - loanMaturity
                    );
                }
                currentInterestRate += RATE_SPACING;
            }
        }
    }

    /*//////////////////////////////////////////////////////////////
                                BORROWER
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoanBorrower
     */
    function repay() external onlyBorrower {
        _repay();
    }

    /**
     * @notice Gets the amount to repay for the ongoing loan for the target tick
     * @param borrowedAmount Total amount of funds borrowed in the target tick
     * @param rate Rate of target tick
     * @param timeDeltaIntoLateRepay Time since maturity in case of late repay
     * @param lateRepaymentRate Rate of late repayment fees
     * @return amountToRepayForTick Total amount of repay of tick
     * @return tickFees Amount of protocol fees for the tick
     */
    function calculateRepayAmount(
        uint256 borrowedAmount,
        uint256 rate,
        uint256 timeDeltaIntoLateRepay,
        uint256 lateRepaymentRate
    ) internal override returns (uint256 amountToRepayForTick, uint256 tickFees) {
        uint256 accrualPeriod = block.timestamp - borrowTimestamp < LOAN_DURATION - REPAYMENT_PERIOD_DURATION
            ? block.timestamp - borrowTimestamp
            : LOAN_DURATION;
        amountToRepayForTick = borrowedAmount.div(TimeValue.getDiscountFactor(rate, accrualPeriod, ONE));

        if (timeDeltaIntoLateRepay > 0) {
            amountToRepayForTick = amountToRepayForTick.div(
                TimeValue.getDiscountFactor(lateRepaymentRate, timeDeltaIntoLateRepay, ONE)
            );
        }
        tickFees = FEES_CONTROLLER.registerInterestFees(amountToRepayForTick - borrowedAmount);
    }

    // No docstring to prevent compilation errors due to parameters being present in docstrings but not used in function
    function getPaymentAmountForTick(
        LoanTypes.Tick memory,
        uint256,
        uint256,
        uint256
    ) internal pure override returns (uint256, uint256) {
        return (0, 0);
    }

    function _getLateRepaymentAccruals(
        uint256 borrowedAmount,
        uint256 timeDeltaLateRepay
    ) internal view override returns (uint256 lateRepaymentAccruals) {
        lateRepaymentAccruals =
            borrowedAmount.div(TimeValue.getDiscountFactor(LATE_REPAYMENT_FEE_RATE, timeDeltaLateRepay, ONE)) -
            borrowedAmount;
    }
}
