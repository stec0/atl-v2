// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../RevolvingCreditLine.sol';

/**
 * @title RevolvingCreditLineDeployer
 * @author Atlendis Labs
 * @notice Library created in order to isolate RevolvingCreditLine deployment for contract size reason
 */
library RevolvingCreditLineDeployer {
    function deploy(
        address rolesManager,
        IPoolCustodian custodian,
        IFeesController feesController,
        bytes storage parametersConfig,
        string storage name,
        string storage symbol
    ) external returns (address) {
        return
            address(new RevolvingCreditLine(rolesManager, custodian, feesController, parametersConfig, name, symbol));
    }
}
