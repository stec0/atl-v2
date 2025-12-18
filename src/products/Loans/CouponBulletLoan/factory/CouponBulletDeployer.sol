// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../CouponBullet.sol';

/**
 * @title CouponBulletDeployer
 * @author Atlendis Labs
 * @notice Library created in order to isolate Coupon Bullet deployment for contract size reason
 */
library CouponBulletDeployer {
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
            new CouponBullet(rolesManager, custodian, feesController, ratesAmountsConfig, durationsConfig, name, symbol)
        );
        return instance;
    }
}
