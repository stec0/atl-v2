// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/rewards/PositionStatus.sol';

/**
 * @title ILoan
 * @author Atlendis Labs
 */
interface ILoan {
    /**
     * @notice Retrieve the general high level information of a position
     * @param positionId ID of the position
     * @return owner Owner of the position
     * @return rate Rate of the position
     * @return depositedAmount Base deposit of the position
     * @return status Current status of the position
     */
    function getPosition(
        uint256 positionId
    ) external view returns (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status);

    /**
     * @notice Retrieve the repartition between borrowed amount and withdrawable amount of the position
     * @param positionId ID of the position
     * @return withdrawable Amount that is not currently borrowed, and can be withdrawn
     * @return borrowedAmount Amount that is currently borrowed
     */
    function getPositionRepartition(
        uint256 positionId
    ) external view returns (uint256 withdrawable, uint256 borrowedAmount);

    /**
     * @notice Retrieve the current overall value of the position, including both borrowed and withdrawable amounts
     * @param positionId ID of the position
     * @return positionCurrentValue Current value of the position
     */
    function getPositionCurrentValue(uint256 positionId) external view returns (uint256 positionCurrentValue);

    /**
     * @notice Retrieves the current accruals of the ongoing loan
     * @return currentAccruals Current total accruals for the current loan
     */
    function getCurrentAccruals() external returns (uint256 currentAccruals);

    /**
     * @notice Returns the total amount of principal borrowed
     * @return totalCurrentBorrowed Total amount borrowed
     */
    function totalBorrowed() external returns (uint256 totalCurrentBorrowed);
}
