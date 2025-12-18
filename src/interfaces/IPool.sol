// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC721/IERC721.sol';

/**
 * @title IPool
 * @author Atlendis Labs
 * @notice Interface of a Position Manager
 */
interface IPool is IERC721 {
    /**
     * @notice Total amount borrowed in the pool
     */
    function totalBorrowed() external view returns (uint256 totalBorrowed);

    /**
     * @notice Total amount borrowed to be repaid in the pool
     */
    function totalToBeRepaid() external view returns (uint256 totalToBeRepaid);

    /**
     * @notice Retrieve a position repartition between borrowed and unborrowed amounts
     * @param positionId ID of the position
     * @return unborrowedAmount Amount of deposit not borrowed
     * @return borrowedAmount Amount of deposit borrowed in the current loan
     */
    function getPositionRepartition(
        uint256 positionId
    ) external view returns (uint256 unborrowedAmount, uint256 borrowedAmount);

    /**
     * @notice Retrieve a position current value, an any time in the pool cycle
     * @param positionId ID of the position
     * @return value Current value of the position, expressed in token precision
     */
    function getPositionCurrentValue(uint256 positionId) external view returns (uint256 value);

    /**
     * @notice Update a position rate
     * @param positionId The ID of the position
     * @param rate The new rate of the position
     */
    function updateRate(uint256 positionId, uint256 rate) external;

    /**
     * @notice Retrieve the current maturity
     * @return maturity The current maturity
     */
    function getMaturity() external view returns (uint256 maturity);

    /**
     * @notice Retrieve the loan duration
     * @return loanDuration The loan duration
     */
    function getLoanDuration() external view returns (uint256 loanDuration);

    /**
     * @notice Retrieve one in the pool token precision
     * @return one One in the pool token precision
     */
    function ONE() external view returns (uint256 one);

    /**
     * @notice Retrieve the address of the custodian
     * @return custodian Address of the custodian
     */
    function CUSTODIAN() external view returns (address custodian);

    /**
     * @notice Retrieve the address of the roles manager
     * @return rolesManager Address of the roles manager
     */
    function getRolesManager() external view returns (address rolesManager);
}
