// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/custodian/PoolCustodian.sol';
import '../Bullet.sol';

/**
 * @title BulletDeployer
 * @author Atlendis Labs
 * @notice Library created in order to isolate Bullet deployment for contract size reason
 */
library BulletDeployer {
    function deploy(
        address rolesManager,
        IPoolCustodian custodian,
        ICentralFeesController feesController,
        bytes storage ratesAmountsConfig,
        bytes storage durationsConfig,
        string storage name,
        string storage symbol
    ) external returns (address) {
        address instance = address(
            new Bullet(rolesManager, custodian, feesController, ratesAmountsConfig, durationsConfig, name, symbol)
        );
        return instance;
    }
}
