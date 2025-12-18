// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title IRCLenders
 * @author Atlendis Labs
 */
interface IRCLLenders {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when a deposit is made on the pool
     * @param positionId ID of the position
     * @param to Receing address of the position
     * @param amount Amount of funds to deposit
     * @param rate Target deposit rate
     * @param epochId Id of the deposit epoch
     */
    event Deposited(uint256 indexed positionId, address to, uint256 amount, uint256 rate, uint256 epochId);

    /**
     * @notice Emitted when a position is withdrawn
     * @dev amountToWithdraw set to type(uint256).max means a full withdraw
     * @param positionId ID of the position
     * @param amountToWithdraw Amount of funds to be withdrawn
     * @param receivedAmount Amount of funds received by the position owner
     * @param withdrawalFees Amount of fees taken
     */
    event Withdrawn(
        uint256 indexed positionId,
        uint256 amountToWithdraw,
        uint256 receivedAmount,
        uint256 withdrawalFees
    );

    /**
     * @notice Emitted when the unborrowed part of a borrowed position is detached
     * @param positionId ID of the position
     * @param receivedAmount Amount of funds received by the position owner
     * @param withdrawalFees Amount of fees taken
     */
    event Detached(uint256 indexed positionId, uint256 receivedAmount, uint256 withdrawalFees);

    /**
     * @notice Emitted when a position's rate is updated
     * @param positionId ID of the position
     * @param newRate New rate of the position
     * @param movedAmount Amount moved to the new rate
     */
    event RateUpdated(uint256 indexed positionId, uint256 newRate, uint256 movedAmount);

    /**
     * @notice Emitted when a borrowed position is signalling its intention to not be a part of the next loan
     * @param positionId ID of the position
     * @param loanId ID of the current loan after which the position will be opted out
     */
    event OptedOut(uint256 indexed positionId, uint256 loanId);

    /**
     * @notice Emitted when a position is fully exited
     * @dev Partial exits are only possible for fully matched positions
     * @param positionId ID of the position
     * @param isFullyExited True if the position is fully exited, false if it is partially exited
     * @param unborrowedAmount Withdrawn unborrowed amount
     * @param borrowedAmountToExit Amount of borrowed funds to exit
     * @param receivedAmount Amount of funds received by the position owner
     * @param exitFees Amount of fees taken
     */
    event Exited(
        uint256 indexed positionId,
        bool isFullyExited,
        uint256 unborrowedAmount,
        uint256 borrowedAmountToExit,
        uint256 receivedAmount,
        uint256 exitFees
    );

    /**
     * @notice Emitted when a position is reconfigured for the next loan
     * @param positionId ID of the target position
     * @param newPositionId ID of the newly created position
     * @param to Recipient of the newly created position
     * @param amount Amount that was reconfigured in the new position
     * @param rate Rate of the new position
     */
    event Reconfigured(uint256 indexed positionId, uint256 newPositionId, address to, uint256 amount, uint256 rate);

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Deposit funds to the target rate tick
     * @param rate Rate to which deposit funds
     * @param amount Amount of funds to deposit
     * @param to Receing address of the position
     * @return positionId ID of the newly minted position
     *
     * Emits a {Deposited} event
     */
    function deposit(uint256 rate, uint256 amount, address to) external returns (uint256 positionId);

    /**
     * @notice Withdraw funds from the order book
     * @dev amountToWithdraw set to type(uint256).max means a full withdraw
     * @dev amountToWithdraw must be set between 0 and positionCurrentValue
     * @dev full withdrawals need the pool approval to transfer the position
     * @dev a successful full withdraw will burn the position
     * @param positionId ID of the position
     * @param amountToWithdraw Address of the fees controller
     * @return receivedAmount Amount actually received by the lender
     * @return fees Amount of fees taken
     *
     * Emits a {Withdrawn} event
     */
    function withdraw(
        uint256 positionId,
        uint256 amountToWithdraw
    ) external returns (uint256 receivedAmount, uint256 fees);

    /**
     * @notice Withdrawn the unborrowed part of a borrowed position
     * @param positionId ID of the position
     * @return receivedAmount Amount actually received by the lender
     * @return fees Amount of fees taken
     *
     * Emits a {Detached} event
     */
    function detach(uint256 positionId) external returns (uint256 receivedAmount, uint256 fees);

    /**
     * @notice Update the rate of a position
     * @param positionId ID of the position
     * @param newRate New rate of the position
     *
     * Emits a {RateUpdated} event
     */
    function updateRate(uint256 positionId, uint256 newRate) external;

    /**
     * @notice Opt out a borrowed position from a loan and remove it from the borrowable funds
     * @param positionId The ID of the position
     *
     * Emits a {OptedOut} event
     */
    function optOut(uint256 positionId) external;

    /**
     * @notice Exit a position from the current loan
     * @dev will reallocate the borrowed part of the position as well as realized accrualas, and withdraw the unborrowed part of the position
     * @dev borrowedAmountToExit set to type(uint256).max means a full exit
     * @dev partial exits are only possible for fully matched positions
     * @dev full exits will burn the position and need pool approval to transfer it
     * @param positionId ID of the position
     * @param borrowedAmountToExit Address of the fees controller
     * @return receivedAmount Amount actually received by the lender
     * @return fees Amount of fees taken
     *
     * Emits a {Exited} event and one {ExitedAmountRedistributedInTick} event per recipient tick
     * @dev ExitedAmountRedistributedInTick event is declared in LenderLogic library
     */
    function exit(
        uint256 positionId,
        uint256 borrowedAmountToExit
    ) external returns (uint256 receivedAmount, uint256 fees);

    /**
     * @notice Reconfigure a position for an upcoming loan
     * @dev In practice reconfigure will extract funds from the target borrowed position, and use them to reconfigure a new position
     * @dev Only borrowed funds can be reconfigured, unborrowed funds can be detached and deposited in a new position instead
     * @dev The remainder of the funds of a position together with the interest accrued are opted out, to be withdrawn after the reconfigure loan ends
     * @dev Reconfigured positions are set to be included in the target tick for the next loan, no action can be taken against them until the current loan is repaid
     * @dev After reconfigured positions are included in the tick for the next loan, they act as a normal position
     * @dev Reconfiguring a position is compatible with loan rollovers, practically allowing the lender to update the rate of borrowed funds for the next loan
     * @param positionId ID of the target position
     * @param rate Target rate for the reconfigured position
     * @param amount Amount of funds to extract from the target position, to be used to reconfigure a new position
     * @return newPositionId ID of the newly created position
     *
     * Emits a {Reconfigured} event
     */
    function reconfigure(uint256 positionId, uint256 rate, uint256 amount) external returns (uint256 newPositionId);
}
