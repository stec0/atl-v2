// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

/**
 * @title NonStandardRepaymentModule
 * @author Atlendis Labs
 * Contract handling the repayment cases not supported by the pool
 * Deployment by governance follows the activation of a non standard repayment procedure on a given pool
 * Follow up interactions of the registered debt tokens is out of scope of this contract
 */
interface INonStandardRepaymentModule {
    /**
     * @notice Emitted when the repayment procedure is determined as a full repayment
     * @param amount Amount of tokens sent by the borrower to repay its loan
     */
    event Repaid(uint256 amount);

    /**
     * @notice Emitted when the root of the compensation merkle tree is set
     * @param root Root of the merkle tree
     */
    event RootSet(bytes32 root);

    /**
     * @notice Emitted when the module gets activated for withdrawals
     * @param moduleActive boolean indicating if withdrawals are enabled
     */
    event ModuleActivated(bool moduleActive);

    /**
     * @notice Emitted when a lender withdraws its compensation in exchange for its position token
     * @param positionId Id of the position to be withdrawn using the non standard repayment module
     * @param positionCurrentValue Current value of the withdrawn position
     * @param withdrawnAmount Amount of tokens sent as compensation during the withdrawal
     */
    event Withdrawn(uint256 positionId, uint256 positionCurrentValue, uint256 withdrawnAmount);

    /**
     * @notice Emitted when governance allows an address to receive debt tokens
     * @param recipient Address allowed to receive debt tokens
     */
    event Allowed(address recipient);

    /**
     * @notice Emitted when governance disallows an address to receive debt tokens
     * @param recipient Address disallowed to receive debt tokens
     */
    event Disallowed(address recipient);

    error NSR_WRONG_PHASE(); // The action is not performed during the right phase of the repayment process
    error NSR_UNAUTHORIZED_TRANSFER(); // The recipient of the debt NFT must be allowed
    error NSR_ONLY_LENDER(); // Only lenders can perform this action
    error NSR_ONLY_BORROWER(); // Only borrowers can perform this action
    error NSR_ROOT_NOT_SET(); // The root of the compensation merkle tree is not set
    error NSR_PROOF_VERIFICATION_FAIL(); // The verification of the withdraw compensation merkle proof failed
    error NSR_NOT_IMPLEMENTED(); // The method is not implemented

    /**
     * @notice Withdraw off chain calculated compensation together with non borrowed amount from the pool in exchange for position token
     * @dev The withdrawal process being finalized with the transfer of the position, it will fail if the caller
     * does not hold the target position
     * @param positionId The id of the position to withdraw
     * @param compensationAmount Amount of the compensation to be withdrawn
     * @param proof Merkle proof that the target position is associated with the right compensation amount
     */
    function withdraw(uint256 positionId, uint256 compensationAmount, bytes32[] calldata proof) external;

    /**
     * @notice A dedicated function that essantially does the same then a direct transfer of the pool's token to the module
     * @param amount The amount transferred to the module that will be distributed
     */
    function repay(uint256 amount) external;

    /**
     * @notice A governance permissioned function to withdraw remaining token balance from module
     */
    function rescue() external;

    /**
     * @notice Allows an address to receive debt tokens
     * @param debtTokenRecipient Recipient address
     */
    function allowDebtRecipient(address debtTokenRecipient) external;

    /**
     * @notice Activate the module by enabling lenders to withdraw
     */
    function toggleActivateModule() external;

    /**
     * @notice Disallows an address to receive debt tokens
     * @param debtTokenRecipient Recipient address
     */
    function disallowDebtRecipient(address debtTokenRecipient) external;

    /**
     * @notice Set the root of the compensation merkle tree
     * @param root Merkle tree root
     */
    function setRoot(bytes32 root) external;
}
