// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

interface ILoanState {
    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when the book building phase has started
     * @param contractAddress Address of the contract
     */
    event BookBuildingPhaseEnabled(address contractAddress, uint256 cancellationFeeEscrow);

    /*//////////////////////////////////////////////////////////////
                                FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the timestamp of the end of the book building phase
     * @return bookBuildingPhaseEndTimestamp The timestamp of the end of the book building phase
     */
    function getBookBuildingPhaseEndTimestamp() external view returns (uint256 bookBuildingPhaseEndTimestamp);

    /**
     * @notice Retrieve the loan duration
     * @return loanDuration The loan duration
     */
    function LOAN_DURATION() external view returns (uint256 loanDuration);

    /**
     * @notice Retrieve the book building period duration
     * @return bookBuildingPeriodDuration The book building period duration
     */
    function BOOK_BUILDING_PERIOD_DURATION() external view returns (uint256 bookBuildingPeriodDuration);

    /**
     * @notice Retrieve the total payment count
     * @return totalPaymentsCount The total number of payments
     */
    function totalPaymentsCount() external view returns (uint256 totalPaymentsCount);
}
