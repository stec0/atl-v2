// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../../../src/periphery/migration/interfaces/IPoolsController.sol';

/**
 * @title MockV1PositionManager
 * @author Atlendis Labs
 * @notice Mock version of the V1 position manager
 */
contract MockV1PositionManager {
    uint128 public borrowedAmount;
    bytes32 public poolHash;
    uint128 public rate;
    address public underlyingToken;
    IPoolsController public _pools;

    function transferFrom(address, address, uint256) public pure {
        return;
    }

    function getPositionRepartition(uint128) public view returns (uint128 _borrowedAmount, uint128) {
        return (borrowedAmount, 0);
    }

    function position(
        uint128
    )
        public
        view
        returns (bytes32 _poolHash, uint128, uint128 _rate, address _underlyingToken, uint128, uint128, uint128)
    {
        return (poolHash, 0, rate, underlyingToken, 0, 0, 0);
    }

    function pools() public view returns (IPoolsController poolsController) {
        return _pools;
    }

    function setPools(IPoolsController newPools) public {
        _pools = newPools;
    }

    function setPosition(bytes32 _poolHash, uint128 _rate, address _underlyingToken, uint128 _borrowedAmount) public {
        poolHash = _poolHash;
        rate = _rate;
        underlyingToken = _underlyingToken;
        borrowedAmount = _borrowedAmount;
    }

    function withdraw(uint128) public pure {
        return;
    }
}
