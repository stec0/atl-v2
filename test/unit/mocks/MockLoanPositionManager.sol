// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import './MockPositionManager.sol';

contract MockLoanPositionManager is MockPositionManager {
    uint256 bookBuildingPhaseEndTimestamp;
    uint256 public BOOK_BUILDING_PERIOD_DURATION;

    constructor(address token, address _rolesManager) MockPositionManager(token, _rolesManager) {
        bookBuildingPhaseEndTimestamp = 5 hours;
        BOOK_BUILDING_PERIOD_DURATION = 1 days;
    }

    function getBookBuildingPhaseEndTimestamp() public view returns (uint256) {
        return bookBuildingPhaseEndTimestamp;
    }

    function updateBookBuildingPhaseEndTimestamp(uint256 v) public {
        bookBuildingPhaseEndTimestamp = v;
    }

    function updateBookBuildingPeriodDuration(uint256 v) public {
        BOOK_BUILDING_PERIOD_DURATION = v;
    }
}
