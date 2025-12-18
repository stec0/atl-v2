// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;

/**
 * @title IPoolsController
 * @notice Management of the pools
 **/
interface IPoolsController {
    /**
     * @notice Returns the parameters of a pool
     * @param poolHash The identifier of the pool
     * @return underlyingToken Address of the underlying token of the pool
     * @return minRate Minimum rate of deposits accepted in the pool
     * @return maxRate Maximum rate of deposits accepted in the pool
     * @return rateSpacing Difference between two rates in the pool
     * @return maxBorrowableAmount Maximum amount of tokens that can be borrowed from the pool
     * @return loanDuration Duration of a loan in the pool
     * @return liquidityRewardsDistributionRate Rate at which liquidity rewards are distributed to lenders
     * @return cooldownPeriod Period after a loan during which a borrower cannot take another loan
     * @return repaymentPeriod Period after a loan end during which a borrower can repay without penalty
     * @return lateRepayFeePerBondRate Penalty a borrower has to pay when it repays late
     * @return liquidityRewardsActivationThreshold Minimum amount of liqudity rewards a borrower has to
     * deposit to active the pool
     **/
    function getPoolParameters(
        bytes32 poolHash
    )
        external
        view
        returns (
            address underlyingToken,
            uint128 minRate,
            uint128 maxRate,
            uint128 rateSpacing,
            uint128 maxBorrowableAmount,
            uint128 loanDuration,
            uint128 liquidityRewardsDistributionRate,
            uint128 cooldownPeriod,
            uint128 repaymentPeriod,
            uint128 lateRepayFeePerBondRate,
            uint128 liquidityRewardsActivationThreshold
        );
}
