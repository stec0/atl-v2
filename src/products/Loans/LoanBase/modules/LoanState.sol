// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../../common/fees/interfaces/ICentralFeesController.sol';
import '../../../../common/custodian/IPoolCustodian.sol';
import '../../../../common/roles-manager/Managed.sol';
import '../../../../libraries/FundsTransfer.sol';
import '../libraries/LoanTimelockLogic.sol';
import '../interfaces/ILoanState.sol';
import '../libraries/LoanTypes.sol';
import '../libraries/LoanErrors.sol';
import '../libraries/LoanValidation.sol';

/**
 * @title LoanState
 * @author Atlendis Labs
 * @notice Implementation of the ILoanState
 */
abstract contract LoanState is Managed, ILoanState {
    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    // Loan integrations
    IPoolCustodian public immutable CUSTODIAN;
    address public immutable TOKEN;
    ICentralFeesController public FEES_CONTROLLER;

    // Loan lifecycle dates
    uint256 public BOOK_BUILDING_PHASE_START_TIMESTAMP;
    uint256 public ORIGINATION_PHASE_START_TIMESTAMP;

    // Loan parameters
    uint256 constant RAY = 1e27;
    uint256 public immutable ONE;
    uint256 public immutable MIN_RATE;
    uint256 public immutable MAX_RATE;
    uint256 public immutable RATE_SPACING;
    uint256 public immutable LOAN_DURATION;
    uint256 public immutable TARGET_ORIGINATION_AMOUNT;
    uint256 public immutable BOOK_BUILDING_PERIOD_DURATION;
    uint256 public immutable ORIGINATION_PERIOD_DURATION;
    uint256 public immutable REPAYMENT_PERIOD_DURATION;
    uint256 public immutable LATE_REPAYMENT_FEE_RATE;
    uint256 public immutable CANCELLATION_FEE_PC;
    uint256 public immutable PAYMENT_PERIOD;
    uint256 public immutable MIN_ORIGINATION_AMOUNT;
    uint256 public minDepositAmount;
    bool public earlyRepayEnabled;

    LoanTypes.PoolPhase public poolPhase;
    mapping(uint256 => LoanTypes.Tick) public ticks;

    uint256 public deposits;
    uint256 public cancellationFeeEscrow;

    uint256 public totalPaymentsCount;
    uint256 public paymentsDoneCount;

    LoanTimelock internal timelock;

    uint256 public nextPositionId;

    /*//////////////////////////////////////////////////////////////
                                CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor
     * @param rolesManager Address of the roles manager contract
     * @param custodian Address of the custodian contract
     * @param feesController Address of the fees controller contract
     * @param ratesAmountsConfig Other Configurations
     * @param durationsConfig Other Configurations
     */
    constructor(
        address rolesManager,
        IPoolCustodian custodian,
        ICentralFeesController feesController,
        bytes memory ratesAmountsConfig,
        bytes memory durationsConfig
    ) Managed(rolesManager) {
        (address token, uint256 decimals) = custodian.getTokenConfiguration();
        TOKEN = token;
        ONE = 10 ** decimals;

        LoanValidation.validateDeployment(ratesAmountsConfig, durationsConfig, decimals);

        (
            MIN_RATE,
            MAX_RATE,
            RATE_SPACING,
            TARGET_ORIGINATION_AMOUNT,
            LATE_REPAYMENT_FEE_RATE,
            CANCELLATION_FEE_PC,
            minDepositAmount,
            MIN_ORIGINATION_AMOUNT
        ) = abi.decode(ratesAmountsConfig, (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256));
        (
            LOAN_DURATION,
            REPAYMENT_PERIOD_DURATION,
            ORIGINATION_PERIOD_DURATION,
            BOOK_BUILDING_PERIOD_DURATION,
            PAYMENT_PERIOD
        ) = abi.decode(durationsConfig, (uint256, uint256, uint256, uint256, uint256));

        if (CANCELLATION_FEE_PC > 0) {
            poolPhase = LoanTypes.PoolPhase.INACTIVE;
        } else {
            poolPhase = LoanTypes.PoolPhase.BOOK_BUILDING;
            BOOK_BUILDING_PHASE_START_TIMESTAMP = block.timestamp;
            emit BookBuildingPhaseEnabled(address(this), 0);
        }

        totalPaymentsCount = PAYMENT_PERIOD > 0 ? LOAN_DURATION / PAYMENT_PERIOD : 0;
        CUSTODIAN = custodian;
        FEES_CONTROLLER = feesController;
        FundsTransfer.approve(token, address(custodian), type(uint256).max);
    }

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/
    /**
     * @dev Allow only if the pool phase is the expected one
     * @param expectedPhase Expected phase
     */
    modifier onlyInPhase(LoanTypes.PoolPhase expectedPhase) {
        _onlyInPhase(expectedPhase);
        _;
    }

    function _onlyInPhase(LoanTypes.PoolPhase expectedPhase) internal view {
        if (poolPhase != expectedPhase) revert LoanErrors.LOAN_INVALID_PHASE();
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get the pool loan duration
     */
    function getLoanDuration() external view returns (uint256 loanDuration) {
        return LOAN_DURATION;
    }

    /**
     * @notice Get the maximum ending timestamp of the book building period
     */
    function getBookBuildingPhaseEndTimestamp() external view returns (uint256 bookBuildingPhaseEndTimestamp) {
        uint256 bookBuildingPhaseStartTimestamp = BOOK_BUILDING_PHASE_START_TIMESTAMP > 0
            ? BOOK_BUILDING_PHASE_START_TIMESTAMP
            : block.timestamp;
        return bookBuildingPhaseStartTimestamp + BOOK_BUILDING_PERIOD_DURATION;
    }
}
