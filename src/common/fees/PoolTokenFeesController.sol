// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';

import './interfaces/IPoolTokenFeesController.sol';
import '../custodian/IPoolCustodian.sol';
import '../roles-manager/Managed.sol';
import '../../interfaces/IPool.sol';
import '../../libraries/FixedPointMathLib.sol';

/**
 * @title PoolTokenFeesController
 * @author Atlendis Labs
 * Contract to gather fees from user actions in pools
 * Allows the contract owner to withdraw fees
 * Simple fee rules, applies a rate to the input amount
 * No introduction of third party fee rules, only takes fees in the pool token kind
 * Fees are held in the pool custodian for the owner to claim
 */
contract PoolTokenFeesController is IPoolTokenFeesController, Managed {
    using FixedPointMathLib for uint256;
    using SafeERC20 for ERC20;

    /*//////////////////////////////////////////////////////////////
                             ERRORS
    //////////////////////////////////////////////////////////////*/

    error FC_ONLY_POOL(); // Function can only be called by the pool
    error FC_POOL_ALREADY_INITIALIZED(); // Function can only be called when the pool has not been initialized

    /*//////////////////////////////////////////////////////////////
                             STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 internal totalFees;
    uint256 internal dueFees;

    uint256 public ONE; // precision of the fees rates

    uint256 public immutable WITHDRAWAL_FEES_RATE;
    uint256 public immutable EXIT_FEES_INFLECTION_THRESHOLD;
    uint256 public immutable EXIT_FEES_MIN_RATE;
    uint256 public immutable EXIT_FEES_INFLEXION_RATE;
    uint256 public immutable EXIT_FEES_MAX_RATE;
    uint256 public immutable BORROWING_FEES_RATE;
    uint256 public immutable INTEREST_FEES_RATE;

    // The state variables below are using immutable styling as they are initialized once
    IPool public POOL;
    address public TOKEN;
    uint256 public LOAN_DURATION;

    /**
     * @dev Constructor
     * @param rolesManager Roles manager contract
     * @param withdrawalFeesRate fee rate taken at lender withdraw
     * @param exitFeesInflectionThreshold result of timeUntilMaturity / loanDuration after which exit fee rate slope changes
     * @param exitFeesMinRate minimum fee rate taken at position exit
     * @param exitFeesInflectionRate fee rate taken at position exit when inflection threshold is reached
     * @param exitFeesMaxRate max fee rate taken at position exit
     * @param borrowingFeesRate fee rate taken at borrow time
     * @param interestFeesRate fee rate taken at repay time
     **/
    constructor(
        IRolesManager rolesManager,
        uint256 withdrawalFeesRate,
        uint256 exitFeesInflectionThreshold,
        uint256 exitFeesMinRate,
        uint256 exitFeesInflectionRate,
        uint256 exitFeesMaxRate,
        uint256 borrowingFeesRate,
        uint256 interestFeesRate
    ) Managed(address(rolesManager)) {
        WITHDRAWAL_FEES_RATE = withdrawalFeesRate;
        EXIT_FEES_INFLECTION_THRESHOLD = exitFeesInflectionThreshold;
        EXIT_FEES_MIN_RATE = exitFeesMinRate;
        EXIT_FEES_INFLEXION_RATE = exitFeesInflectionRate;
        EXIT_FEES_MAX_RATE = exitFeesMaxRate;
        BORROWING_FEES_RATE = borrowingFeesRate;
        INTEREST_FEES_RATE = interestFeesRate;
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IFeesController
     */
    function getInterestFeesRate() external view returns (uint256 interestFeesRate) {
        interestFeesRate = INTEREST_FEES_RATE;
    }

    /**
     * @inheritdoc IFeesController
     */
    function getBorrowingFeesRate() external view returns (uint256 borrowingFeesRate) {
        borrowingFeesRate = BORROWING_FEES_RATE;
    }

    /**
     * @dev Restrict the sender to pool only
     */
    modifier onlyPool() {
        if (msg.sender != address(POOL)) revert FC_ONLY_POOL();
        _;
    }

    /**
     * @inheritdoc IPoolTokenFeesController
     */
    function getTotalFees(address) external view returns (uint256 fees) {
        fees = totalFees;
    }

    /**
     * @inheritdoc IFeesController
     */
    function getDueFees(address) external view returns (uint256 fees) {
        fees = dueFees;
    }

    /**
     * @inheritdoc IFeesController
     */
    function getManagedPool() external view returns (address managedPool) {
        return address(POOL);
    }

    /*//////////////////////////////////////////////////////////////
                             FEES REGISTRATION
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IFeesController
     * @dev Withdrawal fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerWithdrawalFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulUp(WITHDRAWAL_FEES_RATE);
        dueFees += fees;
        totalFees += fees;

        emit WithdrawalFeesRegistered(TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Exit fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerExitFees(uint256 amount, uint256 timeUntilMaturity) external onlyPool returns (uint256 fees) {
        uint256 loanAdvancement = (ONE * (LOAN_DURATION - timeUntilMaturity)) / LOAN_DURATION;
        uint256 actualRate = 0;
        if (loanAdvancement >= EXIT_FEES_INFLECTION_THRESHOLD) {
            actualRate =
                EXIT_FEES_INFLEXION_RATE +
                (EXIT_FEES_MAX_RATE - EXIT_FEES_INFLEXION_RATE)
                    .mul(loanAdvancement - EXIT_FEES_INFLECTION_THRESHOLD)
                    .div(ONE - EXIT_FEES_INFLECTION_THRESHOLD);
        } else {
            actualRate =
                EXIT_FEES_MIN_RATE +
                (EXIT_FEES_INFLEXION_RATE - EXIT_FEES_MIN_RATE).mul(loanAdvancement).div(
                    EXIT_FEES_INFLECTION_THRESHOLD
                );
        }
        fees = amount.mulUp(actualRate);
        dueFees += fees;
        totalFees += fees;

        emit ExitFeesRegistered(TOKEN, fees, actualRate);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Borrowing fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerBorrowingFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulUp(BORROWING_FEES_RATE);
        dueFees += fees;
        totalFees += fees;

        emit BorrowingFeesRegistered(TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Repayment fees are rounded down to maximize amounts within the protocol and prevent underflows when withdrawing
     */
    function registerInterestFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulDown(INTEREST_FEES_RATE);
        dueFees += fees;
        totalFees += fees;

        emit InterestFeesRegistered(TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     */
    function pullDueFees(address) external onlyPool {
        uint256 fees = dueFees;

        dueFees = 0;

        ERC20(TOKEN).safeTransferFrom(address(POOL), address(this), fees);

        emit DuesFeesPulled(TOKEN, fees);
    }

    /*//////////////////////////////////////////////////////////////
                             FEES WITHDRAWAL
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IPoolTokenFeesController
     */
    function withdrawFees(address, uint256 amount, address to) external onlyGovernance {
        if (amount == type(uint256).max) amount = totalFees;
        totalFees -= amount;
        ERC20(TOKEN).safeTransfer(to, amount);

        emit FeesWithdrawn(TOKEN, amount, to);
    }

    /*//////////////////////////////////////////////////////////////
                              GOVERNANCE
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IPoolTokenFeesController
     */
    function initializePool(address managedPool) public onlyGovernance {
        if (address(POOL) != address(0)) revert FC_POOL_ALREADY_INITIALIZED();

        POOL = IPool(managedPool);
        (TOKEN, ) = IPoolCustodian(POOL.CUSTODIAN()).getTokenConfiguration();
        ONE = 10 ** ERC20(TOKEN).decimals();
        LOAN_DURATION = POOL.getLoanDuration();

        FixedPointMathLib.setDenominator(ONE);

        emit PoolInitialized(managedPool);
    }
}
