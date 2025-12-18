// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../interfaces/IPool.sol';
import './../modules/interfaces/IRCLState.sol';
import './../modules/interfaces/IRCLGovernance.sol';
import './../modules/interfaces/IRCLBorrowers.sol';
import './../modules/interfaces/IRCLLenders.sol';

/**
 * @title IRevolvingCreditLine
 * @author Atlendis Labs
 */
interface IRevolvingCreditLine is IRCLLenders, IRCLBorrowers, IRCLGovernance, IRCLState {
    /**
     * @notice Retrieve the repartition between borrowed amount and unborrowed amount of the position
     * @param positionId ID of the position
     * @return unborrowedAmount Amount that is not currently borrowed, and can be withdrawn
     * @return borrowedAmount Amount that is currently borrowed
     */
    function getPositionRepartition(
        uint256 positionId
    ) external view returns (uint256 unborrowedAmount, uint256 borrowedAmount);

    /**
     * @notice Retrieve the current overall value of the position, including both borrowed and unborrowed amounts
     * @param positionId ID of the position
     * @return positionCurrentValue Current value of the position
     */
    function getPositionCurrentValue(uint256 positionId) external view returns (uint256 positionCurrentValue);
}
