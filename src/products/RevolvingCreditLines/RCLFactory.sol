// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../common/custodian/PoolCustodian.sol';
import '../../common/fees/CentralFeesController.sol';
import '../../common/roles-manager/CentralRolesManager.sol';
import '../../interfaces/IProductFactory.sol';
import './libraries/RevolvingCreditLineDeployer.sol';

/**
 * @title RCLFactory
 * @author Atlendis Labs
 * @notice Implementation of the IProductFactory for the Revolving Credit Line product
 */
contract RCLFactory is IProductFactory {
    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    bytes32 public constant PRODUCT_ID = keccak256('RCL');
    address public immutable FACTORY_REGISTRY;
    CentralRolesManager public immutable ROLES_MANAGER;
    CentralFeesController public immutable FEES_CONTROLLER;

    // Temporary storage for deployment inputs in order to not copy in memory for external lib call
    bytes parametersConfigTmp;
    string nameTmp;
    string symbolTmp;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor
     * @param factoryRegistry Address of the factory registry contract
     * @param rolesManager Address of the central roles manager contract
     * @param feesController Address of the central fees controller contract
     */
    constructor(address factoryRegistry, address rolesManager, address feesController) {
        if (factoryRegistry == address(0) || rolesManager == address(0) || feesController == address(0))
            revert ZERO_ADDRESS_NOT_ALLOWED();

        FACTORY_REGISTRY = factoryRegistry;
        ROLES_MANAGER = CentralRolesManager(rolesManager);
        FEES_CONTROLLER = CentralFeesController(feesController);
    }

    /*//////////////////////////////////////////////////////////////
                        EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IProductFactory
     */
    function deploy(
        address,
        bytes memory custodianConfig,
        bytes memory feesControllerConfig,
        bytes memory parametersConfig,
        bytes memory,
        string memory name,
        string memory symbol
    ) external returns (address instance) {
        if (msg.sender != FACTORY_REGISTRY) revert UNAUTHORIZED();
        if (custodianConfig.length != 32) revert INVALID_PRODUCT_PARAMS();
        address token = abi.decode(custodianConfig, (address));
        PoolCustodian custodian = new PoolCustodian(ROLES_MANAGER, ERC20(token));

        parametersConfigTmp = parametersConfig;
        nameTmp = name;
        symbolTmp = symbol;
        instance = RevolvingCreditLineDeployer.deploy(
            address(ROLES_MANAGER),
            custodian,
            FEES_CONTROLLER,
            parametersConfigTmp,
            nameTmp,
            symbolTmp
        );

        if (feesControllerConfig.length != 224) revert INVALID_PRODUCT_PARAMS();
        FEES_CONTROLLER.initializePool(feesControllerConfig, instance);
        custodian.initializePool(instance);
        delete parametersConfigTmp;
        delete nameTmp;
        delete symbolTmp;
    }
}
