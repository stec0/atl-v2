// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/periphery/migration/interfaces/IPoolsController.sol';

/**
 * @title MockV1PoolsController
 * @author Atlendis Labs
 * @notice Mock version of the V1 pools controller
 */
contract MockV1PoolsController is IPoolsController {
    address public underlyingToken;

    constructor(address token) {
        underlyingToken = token;
    }

    function getPoolParameters(
        bytes32
    )
        external
        view
        returns (address, uint128, uint128, uint128, uint128, uint128, uint128, uint128, uint128, uint128, uint128)
    {
        return (underlyingToken, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    }
}
