// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './MockPositionManager.sol';

contract MockRCLPositionManager is MockPositionManager {
    constructor(address token, address _rolesManager) MockPositionManager(token, _rolesManager) {}

    function optOut(uint256 positionId) public {
        require(_exists(positionId));
        statuses[positionId] = PositionStatus.UNAVAILABLE;
    }
}
