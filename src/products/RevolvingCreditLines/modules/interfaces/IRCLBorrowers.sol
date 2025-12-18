// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title IRCLBorrowers
 * @author Atlendis Labs
 */
interface IRCLBorrowers {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted during a borow
     * @param borrowedAmount Amount of funds borrowed against the order book
     * @param fees Total fees taken
     * @param to Receiving address of the borrowed funds
     */
    event Borrowed(uint256 borrowedAmount, uint256 fees, address to);

    /**
     * @notice Emitted during a repayment
     * @param repaidAmount Total amount repaid by the borrower
     * @param fees Total fees taken
     */
    event Repaid(uint256 repaidAmount, uint256 fees);

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Borrow funds from the pool against the order book
     * The to address has to have a borrowed role
     * It is not possible to borrow after the current loan maturity has passed
     * @param to Receiving address of the borrowed funds
     * @param amount Amount of funds to borrow
     *
     * Emits a {Borrowed} event and one {TickBorrowed} event per borrowed tick
     * @dev TickBorrowed event is declared in BorrowerLogic library
     */
    function borrow(address to, uint256 amount) external;

    /**
     * @notice Repay borrowed funds with interest to the pool
     *
     * Emits a {Repaid} event and one {TickRepaid} event per repayed tick
     * @dev TickRepaid event is declared in BorrowerLogic library
     */
    function repay() external;

    /**
     * @notice Rollover the current loan by financing it with a new one
     * @param to Receiving address of the borrowed funds
     * @param newBorrowAmount the amount of the new loan
     *                        Value of 0 enforces a rollover where the repaid amount is equal to the received borrowed amount,
     *                        i.e. no funds are transferred to or from the borrower
     */
    function rollover(address to, uint256 newBorrowAmount) external;
}
