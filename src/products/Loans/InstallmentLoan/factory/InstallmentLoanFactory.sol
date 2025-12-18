// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/custodian/PoolCustodian.sol';
import '../../../../common/fees/CentralFeesController.sol';
import '../../LoanBase/LoanFactoryBase.sol';
import './InstallmentLoanDeployer.sol';

/**
 * @title InstallmentLoanFactory
 * @author Atlendis Labs
 */
contract InstallmentLoanFactory is LoanFactoryBase {
    bytes32 public constant PRODUCT_ID = keccak256('IL');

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
            InstallmentLoanDeployer.deploy(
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
