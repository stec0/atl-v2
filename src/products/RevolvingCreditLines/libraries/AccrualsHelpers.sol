// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../libraries/FixedPointMathLib.sol';
import './DataTypes.sol';
import './Errors.sol';

/**
 * @title AccrualsHelpers
 * @notice Helper functions to compute how interests are accrued in the protocol
 * @author Atlendis Labs
 */
library AccrualsHelpers {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/
    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                CONSTANTS
    //////////////////////////////////////////////////////////////*/
    uint256 constant RAY = 1e27;

    /*//////////////////////////////////////////////////////////////
                            ACCRUALS LOGIC
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Evaluates the increase in yield factor depending on the tick borrow status
     * @dev The result is rounded down given that yield factor is mainly used to compute withdraw values
     * @param tick Target tick
     * @param timeDelta Duration during which the fees accrue
     * @param rate Rate at which the fees accrue
     * @return yieldFactorIncrease Increase in the yield factor value
     */
    function calculateYieldFactorIncrease(
        DataTypes.Tick storage tick,
        uint256 timeDelta,
        uint256 rate
    ) public view returns (uint256 yieldFactorIncrease) {
        // if base epoch was fully exit yield factor does not increase
        if (tick.baseEpochsAmounts.adjustedDeposits == 0) return 0;
        yieldFactorIncrease = accrualsForDown(tick.baseEpochsAmounts.borrowed, timeDelta, rate).divDown(
            tick.baseEpochsAmounts.adjustedDeposits,
            RAY
        );
    }

    /**
     * @notice Evaluates the decrease in yield factor depending on the tick borrow status
     * @dev The result is rounded up given that yield factor is mainly used to compute withdraw values
     * @param tick Target tick
     * @param accruals The absolute amount in yield
     * @return yieldFactorDecrease Decrease in the yield factor value
     */
    function calculateYieldFactorDecrease(
        DataTypes.Tick storage tick,
        uint256 accruals
    ) public view returns (uint256 yieldFactorDecrease) {
        // if base epoch was fully exit yield factor does not decrease
        if (tick.baseEpochsAmounts.adjustedDeposits == 0) return 0;
        yieldFactorDecrease = accruals.divUp(tick.baseEpochsAmounts.adjustedDeposits, RAY);
    }

    /**
     * @notice Calculates the accruals accumulated by an amount during a duration and at a target rate
     * @dev Rounds the result down
     * @param amount Amount to calculate accruals for
     * @param timeDelta Duration during which to calculate the accruals
     * @param rate Accrual rate
     */
    function accrualsForDown(uint256 amount, uint256 timeDelta, uint256 rate) public view returns (uint256 accruals) {
        accruals = ((amount * timeDelta * rate) / 365 days).mulDown(1);
    }

    /**
     * @notice Calculates the accruals accumulated by an amount during a duration and at a target rate
     * @dev Rounds the result down
     * @param amount Amount to calculate accruals for
     * @param timeDelta Duration during which to calculate the accruals
     * @param rate Accrual rate
     */
    function accrualsForUp(uint256 amount, uint256 timeDelta, uint256 rate) public view returns (uint256 accruals) {
        accruals = ((amount * timeDelta * rate) / 365 days).mulUp(1);
    }
}
