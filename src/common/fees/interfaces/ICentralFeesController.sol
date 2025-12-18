// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import './IFeesController.sol';

/**
 * @notice ICentralFeesController
 * @author Atlendis Labs
 * Contract responsible for gathering protocol fees from users
 * actions and making it available for governance to withdraw
 * Is called from the pools contracts directly
 */
interface ICentralFeesController is IFeesController {
    struct PoolFeesData {
        uint256 WITHDRAWAL_FEES_RATE;
        uint256 EXIT_FEES_INFLECTION_THRESHOLD;
        uint256 EXIT_FEES_MIN_RATE;
        uint256 EXIT_FEES_INFLEXION_RATE;
        uint256 EXIT_FEES_MAX_RATE;
        uint256 BORROWING_FEES_RATE;
        uint256 INTEREST_FEES_RATE;
        uint256 feesInPool;
        uint256 ONE; // precision of the fees rates
        uint256 LOAN_DURATION;
        address TOKEN;
    }

    /*//////////////////////////////////////////////////////////////
                             EVENTS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Emitted when management fees are registered
     * @param pool Address of the pool
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     **/
    event WithdrawalFeesRegistered(address pool, address token, uint256 amount);

    /**
     * @notice Emitted when exit fees are registered
     * @param pool Address of the pool
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     * @param rate Exit fees rate
     **/
    event ExitFeesRegistered(address pool, address token, uint256 amount, uint256 rate);

    /**
     * @notice Emitted when borrowing fees are registered
     * @param pool Address of the pool
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     **/
    event BorrowingFeesRegistered(address pool, address token, uint256 amount);

    /**
     * @notice Emitted when repayment fees are registered
     * @param pool Address of the pool
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     * @param pool Address of the pool
     **/
    event InterestFeesRegistered(address pool, address token, uint256 amount);

    /**
     * @notice Emitted when fees are withdrawn from the fee collector
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     * @param to Recipient address of the fees
     **/
    event PartnerFeesWithdrawn(address token, uint256 amount, address to);

    /**
     * @notice Emitted when fees are withdrawn from the fee collector
     * @param token Token address of the fees taken
     * @param amount Amount of fees taken
     * @param to Recipient address of the fees
     **/
    event GovernanceFeesWithdrawn(address token, uint256 amount, address to);

    /**
     * @notice Emitted when the due fees are pulled from the pool
     * @param pool Address of the pool
     * @param token Token address of the fees
     * @param feesPulledForGovernance Amount of due fees pulled for governance
     * @param feesPulledForPartner Amount of due fees pulled for partner
     */
    event DueFeesPulled(address pool, address token, uint256 feesPulledForGovernance, uint256 feesPulledForPartner);

    /**
     * @notice Emitted when the partner address is set
     * @param partner Address of the partner
     */
    event PartnerSet(address partner);

    /**
     * @notice Emitted when partner fee share is set
     * @param partnerFeeShareInPercent Address of the managed pool
     */
    event PartnerFeeShareSet(uint256 partnerFeeShareInPercent);

    /**
     * @notice Emitted when borrowing fees rate on pool is set
     * @param pool Address of the managed pool
     * @param borrowingFeesRate The new borrowing fees rate
     */
    event BorrowingFeesRateSet(address pool, uint256 borrowingFeesRate);

    /**
     * @notice Emitted when exit fees max rate on pool is set
     * @param pool Address of the managed pool
     * @param exitFeesMaxRate The new exit fees max rate
     */
    event ExitFeesMaxRateSet(address pool, uint256 exitFeesMaxRate);

    /**
     * @notice Emitted when exit fees min rate on pool is set
     * @param pool Address of the managed pool
     * @param exitFeesMinRate The new exit fees min rate
     */
    event ExitFeesMinRateSet(address pool, uint256 exitFeesMinRate);

    /**
     * @notice Emitted when exit fees inflection rate on pool is set
     * @param pool Address of the managed pool
     * @param exitFeesInflectionRate The new exit fees inflection rate
     */
    event ExitFeesInflectionRateSet(address pool, uint256 exitFeesInflectionRate);

    /**
     * @notice Emitted when exit fees inflection threshold on pool is set
     * @param pool Address of the managed pool
     * @param exitFeesInflectionThreshold The new exit fees threshold
     */
    event ExitFeesInflectionThresholdSet(address pool, uint256 exitFeesInflectionThreshold);

    /**
     * @notice Emitted when withdrawal fees rate on pool is set
     * @param pool Address of the managed pool
     * @param withdrawalFeeRate The new withdrawal fees rate
     */
    event WithdrawalFeesSet(address pool, uint256 withdrawalFeeRate);

    /**
     * @notice Emitted when interest fees rate on pool is set
     * @param pool Address of the managed pool
     * @param interestFeesRate The new interest fees rate
     */
    event InterestFeesRateSet(address pool, uint256 interestFeesRate);

    /*//////////////////////////////////////////////////////////////
                             VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Returns the interest fee rate
     * @param pool Pool of which the interest  fee rate is to be retrieved
     * @return interestFeesRate Amount of fees taken at repayment
     **/
    function getInterestFeesRate(address pool) external view returns (uint256 interestFeesRate);

    /**
     * @notice Returns the borrowing fees rate
     * @param pool Pool of which the borrowing fee rate is to be retrieved
     * @return borrowingFeesRate Percentage of borrowed amount taken as fees at borrowing
     **/
    function getBorrowingFeesRate(address pool) external view returns (uint256 borrowingFeesRate);

    /**
     * @notice Get the total amount of fees currently held by the contract for the partner for the target token
     * @param token Address of the token for which total fees are queried
     * @return fees Amount of fee held by the contract
     **/
    function getTotalFeesAvailableForTokenPartner(address token) external view returns (uint256 fees);

    /**
     * @notice Get the total amount of fees currently held by the contract for governance for the target token
     * @param token Address of the token for which total fees are queried
     * @return fees Amount of fee held by the contract
     **/
    function getTotalFeesAvailableForTokenGovernance(address token) external view returns (uint256 fees);

    /**
     * @notice Get the amount of fees currently held by the pool contract for the target pool
     * @param pool Address of the pool for which total fees are queried
     * @return fees Amount of fee held by the pool contract
     **/
    function getTotalFeesInPool(address pool) external view returns (uint256 fees);

    /*//////////////////////////////////////////////////////////////
                             EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Withdraws the governance share of fees for all tokens
     * @param to Address to which the token are sent
     *
     * Emits a {GovernanceFeesWithdrawn} event per token
     */
    function withdrawGovernanceFees(address to) external;

    /**
     * @notice Withdraws the governance share of fees for a specific token
     * @param token Token to withdraw the fees for
     * @param to Address to which the token are sent
     *
     * Emits a {GovernanceFeesWithdrawn} event
     */
    function withdrawGovernanceFeesForToken(address token, address to) external;

    /**
     * @notice Withdraws the partner share of fees for all tokens
     * @param to Address to which the token are sent
     *
     * Emits a {PartnerFeesWithdrawn} event per token
     */
    function withdrawPartnerFees(address to) external;

    /**
     * @notice Withdraws the partner share of fees for a specific token
     * @param token Token to withdraw the fees for
     * @param to Address to which the token are sent
     *
     * Emits a {PartnerFeesWithdrawn} event
     */
    function withdrawPartnerFeesForToken(address token, address to) external;

    /**
     * @notice Initialize the managed pool
     * @param feesControllerConfig Fee configuration for the initialized pool
     * @param managedPool Address of the managed pool
     *
     * Emits a {PoolInitialized} event
     */
    function initializePool(bytes memory feesControllerConfig, address managedPool) external;

    /**
     * @notice Sets the partner address
     * @param partner Address of the partner
     *
     * Emits a {PartnerSet} event
     */
    function setPartner(address partner) external;

    /**
     * @notice Sets the global partner fee share
     * @param partnerFeeShareInPercent Value of the partner fee share in percent
     *
     * Emits a {PartnerFeeShareSet} event
     */
    function setPartnerFeeShare(uint256 partnerFeeShareInPercent) external;

    /**
     * @notice Sets the withdrawal fee rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param withdrawalFeeRate Value of fee rate
     *
     * Emits a {WithdrawalFeesSet} event
     */
    function setWithdrawalFeesRate(address pool, uint256 withdrawalFeeRate) external;

    /**
     * @notice Sets the exit fee inflection threshold for a pool
     * @param pool Address of the pool to set the threshold for
     * @param exitFeesInflectionThreshold Value of threshold
     *
     * Emits a {ExitFeesInflectionThresholdSet} event
     */
    function setExitFeesInflectionThreshold(address pool, uint256 exitFeesInflectionThreshold) external;

    /**
     * @notice Sets the exit fee inflection rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param exitFeesInflectionRate Value of fee rate
     *
     * Emits a {ExitFeesInflectionRateSet} event
     */
    function setExitFeesInflectionRate(address pool, uint256 exitFeesInflectionRate) external;

    /**
     * @notice Sets the exit fee min rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param exitFeesMinRate Value of fee rate
     *
     * Emits a {ExitFeesMinRateSet} event
     */
    function setExitFeesMinRate(address pool, uint256 exitFeesMinRate) external;

    /**
     * @notice Sets the exit fee max rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param exitFeesMaxRate Value of fee rate
     *
     * Emits a {ExitFeesMaxRateSet} event
     */
    function setExitFeesMaxRate(address pool, uint256 exitFeesMaxRate) external;

    /**
     * @notice Sets the withdrawal fee rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param borrowingFeesRate Value of fee rate
     *
     * Emits a {BorrowingFeesRateSet} event
     */
    function setBorrowingFeesRate(address pool, uint256 borrowingFeesRate) external;

    /**
     * @notice Sets the interest fee rate for a pool
     * @param pool Address of the pool to set the fee rate for
     * @param interestFeesRate Value of fee rate
     *
     * Emits a {InterestFeesRateSet} event
     */
    function setInterestFeesRate(address pool, uint256 interestFeesRate) external;
}
