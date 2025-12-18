// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../roles-manager/Managed.sol';
import '../RewardsManager.sol';
import './interfaces/IRewardsModule.sol';

/**
 * @title RewardsModule
 * @author Atlendis Labs
 * @dev Abstract contract of a Rewards module
 *      It partially implements the {IRewardsModule} interface.
 *      The disabling of the module and core modifiers are implemented here.
 */
abstract contract RewardsModule is IRewardsModule, Managed {
    /*//////////////////////////////////////////////////////////////
                               STORAGE
    //////////////////////////////////////////////////////////////*/

    address public immutable REWARDS_MANAGER;

    bool public disabled;
    uint256 public disabledAt;

    /*//////////////////////////////////////////////////////////////
                             CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    /**
     * @dev constructor
     * @param rewardsManager Address of the rewards manager contract
     */
    constructor(address rewardsManager) Managed(address(RewardsManager(rewardsManager).getRolesManager())) {
        REWARDS_MANAGER = rewardsManager;
    }

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict sender to Rewards Manager contract
     */
    modifier onlyRewardsManager() {
        if (msg.sender != REWARDS_MANAGER) revert UNAUTHORIZED(msg.sender, REWARDS_MANAGER);
        _;
    }

    /**
     * @dev Trigger the collection of rewards
     */
    modifier rewardsCollector() {
        collectRewards();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                            PUBLIC METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRewardsModule
     */
    function disable(address unallocatedRewardsRecipient) public onlyRewardsManager rewardsCollector {
        if (disabled) revert ALREADY_DISABLED();

        disabled = true;
        disabledAt = block.timestamp;

        uint256 unallocatedRewards = transferUnallocatedRewards(unallocatedRewardsRecipient);

        emit ModuleDisabled(unallocatedRewardsRecipient, unallocatedRewards);
    }

    /**
     * @inheritdoc IRewardsModule
     */
    function allowsUpdateRate() public view virtual onlyRewardsManager returns (bool) {
        return true;
    }

    /**
     * @dev See {IERC165-supportsInterface}.
     */
    function supportsInterface(bytes4 interfaceId) public pure override returns (bool) {
        return interfaceId == type(IRewardsModule).interfaceId;
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Transfer the unallocated rewards to a recipient
     * @param unallocatedRewardsRecipient Recipient address of the unallocated rewards
     * @return unallocatedRewards Amount of transferred unallocated rewards in rewards token decimals
     */
    function transferUnallocatedRewards(
        address unallocatedRewardsRecipient
    ) internal virtual returns (uint256 unallocatedRewards);

    /**
     * @inheritdoc IRewardsModule
     */
    function collectRewards() public virtual {}
}
