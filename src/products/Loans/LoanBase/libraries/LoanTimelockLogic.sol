// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../interfaces/ITimelock.sol';

struct LoanTimelock {
    uint256 readyTimestamp;
    address recipient;
    uint256 executedAt;
}

/**
 * @title LoanTimelockLogic
 * @author AtlendisLabs
 * @dev Contains the utilities methods associated to the manipulation of the Timelock for a loan product
 */
library LoanTimelockLogic {
    /**
     * @dev Initiate the timelock
     * @param timelock Timelock
     * @param delay Delay in seconds
     * @param recipient Recipient address
     */
    function initiate(LoanTimelock storage timelock, uint256 delay, address recipient) internal {
        if (timelock.readyTimestamp != 0) revert ITimelock.TIMELOCK_ALREADY_INITIATED();
        timelock.readyTimestamp = block.timestamp + delay;
        timelock.recipient = recipient;
        timelock.executedAt = 0;
    }

    /**
     * @dev Execute the timelock
     * @param timelock Timelock
     */
    function execute(LoanTimelock storage timelock) internal {
        if (timelock.readyTimestamp == 0) revert ITimelock.TIMELOCK_INEXISTANT();
        if (timelock.executedAt > 0) revert ITimelock.TIMELOCK_ALREADY_EXECUTED();
        if (block.timestamp < timelock.readyTimestamp) revert ITimelock.TIMELOCK_NOT_READY();
        timelock.executedAt = block.timestamp;
    }

    /**
     * @dev Cancel the timelock
     * @param timelock Timelock
     */
    function cancel(LoanTimelock storage timelock) internal {
        if (timelock.readyTimestamp == 0) revert ITimelock.TIMELOCK_INEXISTANT();
        if (timelock.executedAt > 0) revert ITimelock.TIMELOCK_ALREADY_EXECUTED();
        delete timelock.readyTimestamp;
        delete timelock.recipient;
    }
}
