// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './interfaces/IRevolvingCreditLine.sol';
import './libraries/DataTypes.sol';
import './modules/RCLBorrowers.sol';
import './modules/RCLGovernance.sol';
import './modules/RCLLenders.sol';
import './modules/RCLState.sol';

/**
 * @title RevolvingCreditLine
 * @author Atlendis Labs
 * @notice Implementation of the IRevolvingCreditLines
 */
contract RevolvingCreditLine is IRevolvingCreditLine, RCLState, RCLGovernance, RCLBorrowers, RCLLenders {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Constructor - pass parameters to modules
     * @param _rolesManager Address of the roles manager
     * @param custodian Address of the custodian
     * @param feesController Address of the fees controller
     * @param parametersConfig Order book parameters
     * @param name ERC721 name of the positions
     * @param symbol ERC721 symbol of the positions
     */
    constructor(
        address _rolesManager,
        IPoolCustodian custodian,
        IFeesController feesController,
        bytes memory parametersConfig,
        string memory name,
        string memory symbol
    ) RCLLenders(name, symbol) RCLState(_rolesManager, custodian, feesController, parametersConfig) {}

    /**
     * @inheritdoc IRevolvingCreditLine
     */
    function getPositionRepartition(
        uint256 positionId
    ) public view returns (uint256 unborrowedAmount, uint256 borrowedAmount) {
        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);
        return PositionHelpers.getPositionRepartition(tick, position, referenceLoan, currentLoan);
    }

    /**
     * @inheritdoc IRevolvingCreditLine
     */
    function getPositionCurrentValue(uint256 positionId) public view returns (uint256 positionCurrentValue) {
        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

        positionCurrentValue = PositionHelpers.getPositionCurrentValue(tick, position, referenceLoan, currentLoan);
    }
}
