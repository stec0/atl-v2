// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title IMigration
 * @author Atlendis Labs
 * @notice Interface for position migration between pool versions
 */
interface IMigration {
    error MIG_ZERO_INPUT(); // Zero values input when creating a migration contract
    error MIG_MISMATCHED_TOKENS(); // Origin and destination pools tokens do not match
    error MIG_POSITION_BORROWED(); // Borrowed position cannot be migrated
    error MIG_WRONG_ORIGIN_POOL(); // A migration contract only handles a single origin pool contract

    /**
     * @notice Migrate a position from origin pool to destination pool
     * @param tokenId ID of the position to migrate
     */
    function migrate(uint256 tokenId) external;
}
