// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../LoanBase/interfaces/IPayableLoan.sol';
import '../LoanBase/LoanBase.sol';

/**
 * @title InstallmentLoan
 * @author Atlendis Labs
 */
contract InstallmentLoan is LoanBase, IPayableLoan {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;
    using LoanLogic for LoanTypes.Tick;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 public principalRepaid;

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
        return _getPayableLoanPositionCurrentValue(positionId);
    }

    /**
     * @inheritdoc ILoan
     */
    function getCurrentAccruals() external view override returns (uint256 currentAccruals) {
        return _getPaymentsLoanCurrentAccruals();
    }

    /**
     * @inheritdoc ILoan
     */
    function totalBorrowed() external view override returns (uint256 totalCurrentBorrowed) {
        return totalBorrowedStatic - principalRepaid;
    }

    /**
     * @inheritdoc ILoan
     */
    function getPositionRepartition(
        uint256 positionId
    ) public view override returns (uint256 withdrawable, uint256 borrowedAmount) {
        /// @dev checks if position exists
        ownerOf(positionId);
        (withdrawable, borrowedAmount) = LoanLogic.getPayableLoanPositionRepartition(
            ticks[positions[positionId].rate],
            positions[positionId],
            poolPhase,
            paymentsDoneCount
        );
    }

    /*//////////////////////////////////////////////////////////////
                                BORROWER
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IPayableLoan
     */
    /// @notice Can only be used to make due installment payments if the last installment payment is not due
    function makePaymentsDue() external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.ISSUED) {
        uint256 paymentsToMake = _getNumberOfPaymentsExpired() - paymentsDoneCount;
        principalRepaid += (totalBorrowedStatic * paymentsToMake).div(totalPaymentsCount * ONE);
        _makePaymentsDue({finalPayment: false});
    }

    /**
     * @inheritdoc ILoanBorrower
     */
    /// @notice Is the final repay and can only be used to make due installments if the final installment payment is due
    function repay() external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.ISSUED) {
        /// @dev repay needs to happen before installment payment so that paymentsDone does not get distorted
        _repay();
        _makePaymentsDue({finalPayment: true});
        principalRepaid = totalBorrowedStatic;
    }

    /**
     * @notice Gets the amount to repay for the ongoing loan for the target tick
     * @param timeDeltaIntoLateRepay Time since maturity in case of late repay
     * @param lateRepaymentRate Rate of late repayment fees
     * @return amountToRepayForTick Total amount of repay of tick
     * @return tickFees Amount of protocol fees for the tick
     */
    function calculateRepayAmount(
        uint256,
        uint256 rate,
        uint256 timeDeltaIntoLateRepay,
        uint256 lateRepaymentRate
    ) internal view override returns (uint256 amountToRepayForTick, uint256 tickFees) {
        if (timeDeltaIntoLateRepay == 0) return (0, 0);
        uint256 paymentsToMake = _getNumberOfPaymentsExpired() - paymentsDoneCount;

        amountToRepayForTick = ((ticks[rate].singlePaymentAmount - ticks[rate].singlePaymentEarnings) *
            paymentsToMake *
            timeDeltaIntoLateRepay).mul(lateRepaymentRate).div(365 days * ONE);
        tickFees = 0;
    }

    function _getLateRepaymentAccruals(
        uint256 borrowedAmount,
        uint256 timeDeltaLateRepay
    ) internal view override returns (uint256 lateRepaymentAccruals) {
        lateRepaymentAccruals = ((((totalPaymentsCount - paymentsDoneCount) * borrowedAmount) / totalPaymentsCount) *
            timeDeltaLateRepay).mul(LATE_REPAYMENT_FEE_RATE).div(365 days * ONE);
    }

    /**
     * @notice Get the amount of a single payment, as well at its earnings
     * @param tick Target tick
     * @param rate Rate of the tick
     * @param paymentPeriod Period of time during two payments
     * @param totalPaymentsCount Total number of payments for the loan
     * @return paymentAmount Amount of a single coupon payment
     * @return earnings Part of earnings of the payment
     */
    function getPaymentAmountForTick(
        LoanTypes.Tick memory tick,
        uint256 rate,
        uint256 paymentPeriod,
        uint256 totalPaymentsCount
    ) internal view override returns (uint256 paymentAmount, uint256 earnings) {
        paymentAmount = tick
            .borrowedAmount
            .mul(ONE + LoanLogic.getPaymentRate(rate, paymentPeriod, ONE) * totalPaymentsCount)
            .div(totalPaymentsCount * ONE);
        earnings = paymentAmount - tick.borrowedAmount.div(totalPaymentsCount * ONE);
    }
}
