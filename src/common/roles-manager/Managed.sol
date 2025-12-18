// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/utils/introspection/IERC165.sol';

import './interfaces/IManaged.sol';

/**
 * @title Managed
 * @author Atlendis Labs
 * @notice Implementation of the IManaged interface
 */
abstract contract Managed is IManaged {
    IRolesManager internal rolesManager;

    /**
     * @dev Constructor
     * @param _rolesManager Roles Manager contract address
     */
    constructor(address _rolesManager) {
        if (!IERC165(_rolesManager).supportsInterface(type(IRolesManager).interfaceId)) revert WRONG_INPUT();
        rolesManager = IRolesManager(_rolesManager);
    }

    /**
     * @dev Restrict the sender to governance only
     */
    modifier onlyGovernance() {
        _onlyGovernance();
        _;
    }

    function _onlyGovernance() internal view {
        if (!rolesManager.isGovernance(msg.sender)) revert ONLY_GOVERNANCE();
    }

    /**
     * @inheritdoc IManaged
     */
    function updateRolesManager(address _rolesManager) external onlyGovernance {
        if (!IERC165(_rolesManager).supportsInterface(type(IRolesManager).interfaceId)) revert WRONG_INPUT();
        rolesManager = IRolesManager(_rolesManager);
        emit RolesManagerUpdated(address(rolesManager));
    }

    /**
     * @inheritdoc IManaged
     */
    function getRolesManager() public view returns (IRolesManager) {
        return rolesManager;
    }
}
