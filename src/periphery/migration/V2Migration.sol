// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/IERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';

import './interfaces/IMigration.sol';
import '../../products/RevolvingCreditLines/RevolvingCreditLine.sol';

/**
 * @title V2Migration
 * @author Atlendis Labs
 * @notice Migrate V2 pool to other V2 pool
 */
contract V2Migration is IMigration {
    using SafeERC20 for IERC20;

    RevolvingCreditLine public immutable ORIGIN_POOL;
    RevolvingCreditLine public immutable DESTINATION_POOL;
    IERC20 public immutable TOKEN;

    /**
     * @notice Constructor for the migration contract
     * @param _originPool address of the migration origin pool
     * @param _destinationPool address of the migration destination pool
     */
    constructor(RevolvingCreditLine _originPool, RevolvingCreditLine _destinationPool) {
        if (address(_originPool) == address(0) || address(_destinationPool) == address(0)) revert MIG_ZERO_INPUT();
        ORIGIN_POOL = _originPool;
        DESTINATION_POOL = _destinationPool;

        (address originToken, ) = ORIGIN_POOL.CUSTODIAN().getTokenConfiguration();
        (address destinationToken, ) = DESTINATION_POOL.CUSTODIAN().getTokenConfiguration();
        if (originToken != destinationToken) revert MIG_MISMATCHED_TOKENS();
        TOKEN = IERC20(originToken);
    }

    /**
     * @inheritdoc IMigration
     */
    function migrate(uint256 tokenId) public {
        // get the position and withdraw it from origin pool
        ORIGIN_POOL.transferFrom(msg.sender, address(this), tokenId);
        (, uint256 positionRate, , , , , , ) = ORIGIN_POOL.positions(tokenId);
        ORIGIN_POOL.withdraw(tokenId, type(uint256).max);

        // deposit the funds into the new pool and send the new position to the user
        // @dev we deposit the full balance of the contract instead of getting the current position value
        // to directly inherit fees calculation from the withdraw action
        uint256 positionValue = TOKEN.balanceOf(address(this));
        TOKEN.safeIncreaseAllowance(address(DESTINATION_POOL.CUSTODIAN()), positionValue);
        DESTINATION_POOL.deposit(positionRate, positionValue, msg.sender);
    }
}
