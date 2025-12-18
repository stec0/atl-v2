// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../common/fees/CentralFeesController.sol';
import '../common/roles-manager/CentralRolesManager.sol';

/**
 * @title IProductFactory
 * @author Atlendis Labs
 * @notice Interface of the factory contract in charge of deploying instance of one dedicated product
 *         One Product Factory is deployed per product
 *         Used by the Factory Router contract in order to deploy instances of any products
 */
interface IProductFactory {
    /**
     * @notice Thrown when a zero address is set as input
     */
    error ZERO_ADDRESS_NOT_ALLOWED();

    /**
     * @notice Thrown when constructor data is invalid
     */
    error INVALID_PRODUCT_PARAMS();

    /**
     * @notice Thrown when sender is not authorized
     */
    error UNAUTHORIZED();

    /**
     * @notice Deploy an instance of the product
     * @param governance Address of the governance of the product instance
     * @param custodianConfig Custodian-specific configurations, encoded as bytes
     * @param feesControllerConfig FeesController-specific configurations, encoded as bytes
     * @param parametersConfigFirstPart First batch of parameters-specific configurations specific, encoded as bytes
     * @param parametersConfigSecondPart Second batch of parameters-specific configurations specific, encoded as bytes
     * @param name Name of the ERC721 token associated to the product instance
     * @param symbol Symbol of the ERC721 token associated to the product instance
     * @return instance The address of the deployed product instance
     */
    function deploy(
        address governance,
        bytes memory custodianConfig,
        bytes memory feesControllerConfig,
        bytes memory parametersConfigFirstPart,
        bytes memory parametersConfigSecondPart,
        string memory name,
        string memory symbol
    ) external returns (address instance);
}
