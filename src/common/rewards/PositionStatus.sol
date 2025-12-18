// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @notice Enum of the position status
 */
enum PositionStatus {
    // The position is available for borrowing
    AVAILABLE,
    // The position is borrowed
    BORROWED,
    // The position is not available for borrowing
    UNAVAILABLE
}
