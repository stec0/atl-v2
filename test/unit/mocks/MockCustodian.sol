// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/common/custodian/IPoolCustodian.sol';
import '../../../src/common/roles-manager/interfaces/IRolesManager.sol';

contract MockCustodian is IPoolCustodian {
    uint256 public pendingRewardsAmount;
    uint256 public generatedRewardsAmount;
    uint256 public previousGeneratedRewardsAmount;
    uint256 public assetDecimals = 18;
    address public poolToken;

    uint256 public withdrawnRewards;

    address pool;
    address rewardsOperator;
    IRolesManager rolesManager;

    constructor(IRolesManager _rolesManager) {
        rolesManager = _rolesManager;
    }

    function getAssetDecimals() public view returns (uint256 decimals) {
        return assetDecimals;
    }

    function getTokenConfiguration() external view returns (address token, uint256 decimals) {
        return (poolToken, assetDecimals);
    }

    function deposit(uint256, address) public pure {
        return;
    }

    function exceptionalDeposit(uint256) public pure {
        return;
    }

    function withdraw(uint256, address) public pure {
        return;
    }

    function withdrawAllDeposits(address) public pure returns (uint256) {
        return 0;
    }

    function setAssetDecimals(uint256 decimals) public {
        assetDecimals = decimals;
    }

    function setToken(address token) public {
        poolToken = token;
    }

    function supportsInterface(bytes4) public pure returns (bool) {
        return true;
    }

    function getRolesManager() public view returns (IRolesManager) {
        return rolesManager;
    }

    function updateRolesManager(address _rolesManager) public {
        rolesManager = IRolesManager(_rolesManager);
    }

    function initializePool(address _pool) public {
        pool = _pool;
    }
}
