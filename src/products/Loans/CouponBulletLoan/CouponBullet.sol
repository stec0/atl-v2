// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../LoanBase/interfaces/IPayableLoan.sol';
import '../LoanBase/LoanBase.sol';

/**
 * @title BulletLoan
 * @author Atlendis Labs
 */
contract CouponBullet is LoanBase, IPayableLoan {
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
     * @inheritdoc ILoanBorrower
     */
    function repay() external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.ISSUED) {
        _repay();
        _makePaymentsDue({finalPayment: true});
    }

    /**
     * @notice Gets the amount to repay for the ongoing loan for the target tick
     * @param borrowedAmount Total amount of funds borrowed in the target tick
     * @param timeDeltaIntoLateRepay Time since maturity in case of late repay
     * @param lateRepaymentRate Rate of late repayment fees
     * @return amountToRepayForTick Total amount of repay of tick
     * @return tickFees Amount of protocol fees for the tick
     */
    function calculateRepayAmount(
        uint256 borrowedAmount,
        uint256,
        uint256 timeDeltaIntoLateRepay,
        uint256 lateRepaymentRate
    ) internal view override returns (uint256 amountToRepayForTick, uint256 tickFees) {
        if (timeDeltaIntoLateRepay > 0) {
            amountToRepayForTick =
                borrowedAmount +
                (borrowedAmount * timeDeltaIntoLateRepay).mul(lateRepaymentRate).div(365 days * ONE);
        } else {
            amountToRepayForTick = borrowedAmount;
        }
        tickFees = 0;
    }

    function _getLateRepaymentAccruals(
        uint256 borrowedAmount,
        uint256 timeDeltaLateRepay
    ) internal view override returns (uint256 lateRepaymentAccruals) {
        lateRepaymentAccruals = (borrowedAmount * timeDeltaLateRepay).mul(LATE_REPAYMENT_FEE_RATE).div(365 days * ONE);
    }

    /**
     * @inheritdoc IPayableLoan
     */
    function makePaymentsDue() external onlyBorrower onlyInPhase(LoanTypes.PoolPhase.ISSUED) {
        _makePaymentsDue({finalPayment: false});
    }

    /**
     * @notice Get the amount of a single payment, as well at its earnings
     * @param tick Target tick
     * @param rate Rate of the tick
     * @param paymentPeriod Period of time during two payments
     * @return couponPaymentForTick Amount of a single coupon payment
     * @return earnings Part of earnings of the payment
     */
    function getPaymentAmountForTick(
        LoanTypes.Tick memory tick,
        uint256 rate,
        uint256 paymentPeriod,
        uint256
    ) internal view override returns (uint256 couponPaymentForTick, uint256 earnings) {
        couponPaymentForTick = tick.borrowedAmount.mul(LoanLogic.getPaymentRate(rate, paymentPeriod, ONE));
        earnings = couponPaymentForTick;
    }
}
