// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/custodian/PoolCustodian.sol';
import '../../../../common/fees/CentralFeesController.sol';
import '../../LoanBase/LoanFactoryBase.sol';
import './BulletDeployer.sol';

/**
 * @title BulletFactory
 * @author Atlendis Labs
 */
contract BulletFactory is LoanFactoryBase {
    bytes32 public constant PRODUCT_ID = keccak256('BULLET');

    /**
     * @dev Constructor
     * @param factoryRegistry Address of the factory registry contract
     * @param rolesManager Address of the central roles manager contract
     * @param feesController Address of the central fees controller contract
     */
    constructor(
        address factoryRegistry,
        address rolesManager,
        address feesController
    ) LoanFactoryBase(factoryRegistry, rolesManager, feesController) {}

    /*//////////////////////////////////////////////////////////////
                        OVERRIDES
    //////////////////////////////////////////////////////////////*/

    function deployPool(
        address rolesManager,
        PoolCustodian custodian,
        CentralFeesController feesController
    ) internal override returns (address) {
        return
            BulletDeployer.deploy(
                rolesManager,
                custodian,
                feesController,
                ratesAmountsConfigTmp,
                durationsConfigTmp,
                nameTmp,
                symbolTmp
            );
    }
}
