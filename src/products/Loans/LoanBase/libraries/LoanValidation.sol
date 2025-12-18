// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title LoanValidation
 * @author Atlendis Labs
 */
library LoanValidation {
    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Thrown when invalid payment period input is given
     */
    error PAYMENT_PERIOD();

    /**
     * @notice Thrown when the repayment period is higher than the payment period
     */
    error REPAYMENT_PERIOD_TOO_HIGH();

    /**
     * @notice Thrown when constructor data is invalid
     */
    error INVALID_PRODUCT_PARAMS();

    /**
     * @notice Thrown when min origination amount is less than target origination amount
     */
    error INVALID_ORIGINATION_PARAMETERS();

    /**
     * @notice Thrown when invalid rate boundaries parameters are given
     */
    error INVALID_RATE_BOUNDARIES();

    /**
     * @notice Thrown when zero rate spacing input is given
     */
    error INVALID_ZERO_RATE_SPACING();

    /**
     * @notice Thrown when invalid rate parameters are given
     */
    error INVALID_RATE_PARAMETERS();

    /**
     * @notice Thrown when an invalid percentage input is given
     */
    error INVALID_PERCENTAGE_VALUE();

    /**
     * @notice Thrown when min deposit amount is set as zero
     */
    error INVALID_ZERO_MIN_DEPOSIT_AMOUNT();

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation of the parameters used for the pool deployment
     * @dev Parameters are packed in bytes to improve readability and prevent stack too deep errors
     * @param ratesAmountsConfig Parameters related to rates and amounts configuration for the pool
     * @param durationsConfig Parameters related to durations configuration for the pool
     * @param decimals Precision of the underlying token
     */
    function validateDeployment(
        bytes memory ratesAmountsConfig,
        bytes memory durationsConfig,
        uint256 decimals
    ) public pure {
        if (ratesAmountsConfig.length != 256) revert INVALID_PRODUCT_PARAMS();
        if (durationsConfig.length != 160) revert INVALID_PRODUCT_PARAMS();

        (
            uint256 minRate,
            uint256 maxRate,
            uint256 rateSpacing,
            uint256 targetOrigination,
            ,
            uint256 cancellationFeePc,
            uint256 minDepositAmount,
            uint256 minOrigination
        ) = abi.decode(ratesAmountsConfig, (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256));

        (uint256 loanDuration, uint256 repaymentPeriod, , , uint256 paymentPeriod) = abi.decode(
            durationsConfig,
            (uint256, uint256, uint256, uint256, uint256)
        );

        uint256 ONE = 10 ** decimals;

        if (minOrigination > targetOrigination) revert INVALID_ORIGINATION_PARAMETERS();
        if (minRate >= maxRate) revert INVALID_RATE_BOUNDARIES();
        if (rateSpacing == 0) revert INVALID_ZERO_RATE_SPACING();
        if ((maxRate - minRate) % rateSpacing != 0) revert INVALID_RATE_PARAMETERS();
        if (cancellationFeePc >= ONE) revert INVALID_PERCENTAGE_VALUE();
        if (minDepositAmount == 0) revert INVALID_ZERO_MIN_DEPOSIT_AMOUNT();

        if ((paymentPeriod > 0 && (loanDuration % paymentPeriod != 0)) || paymentPeriod > loanDuration)
            revert PAYMENT_PERIOD();
        if (paymentPeriod > 0 && repaymentPeriod > paymentPeriod) revert REPAYMENT_PERIOD_TOO_HIGH();
    }
}
