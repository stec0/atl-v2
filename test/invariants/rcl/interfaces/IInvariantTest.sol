// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

interface IInvariantTest {
    function currentTimestamp() external view returns (uint256 currentTimestamp_);

    function setCurrentTimestamp(uint256 currentTimestamp_) external;
}
