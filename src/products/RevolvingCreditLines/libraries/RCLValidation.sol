// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title RCLValidation
 * @author Atlendis Labs
 */
library RCLValidation {
    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Thrown when constructor data is invalid
     */
    error INVALID_PRODUCT_PARAMS();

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
     * @notice Thrown when min deposit amount is set as zero
     */
    error INVALID_ZERO_MIN_DEPOSIT_AMOUNT();

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation of the parameters used for the pool deployment
     * @dev Parameters are packed in bytes to improve readability and prevent stack too deep errors
     * @param parametersConfig Parameters related to the pool configuration
     */
    function validateDeployment(bytes memory parametersConfig) public pure {
        if (parametersConfig.length != 256) revert INVALID_PRODUCT_PARAMS();

        (, uint256 minRate, uint256 maxRate, uint256 rateSpacing, , , , uint256 minDepositAmount) = abi.decode(
            parametersConfig,
            (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256)
        );

        if (minRate >= maxRate) revert INVALID_RATE_BOUNDARIES();
        if (rateSpacing == 0) revert INVALID_ZERO_RATE_SPACING();
        if ((maxRate - minRate) % rateSpacing != 0) revert INVALID_RATE_PARAMETERS();
        if (minDepositAmount == 0) revert INVALID_ZERO_MIN_DEPOSIT_AMOUNT();
    }
}
