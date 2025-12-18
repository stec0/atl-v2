// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/security/ReentrancyGuard.sol';
import '../../../common/custodian/IPoolCustodian.sol';
import '../../../common/fees/interfaces/IFeesController.sol';
import '../../../common/non-standard-repayment/INonStandardRepaymentModule.sol';
import '../../../common/roles-manager/Managed.sol';
import '../../../libraries/FundsTransfer.sol';
import './../libraries/DataTypes.sol';
import './../libraries/Errors.sol';
import './../libraries/RCLValidation.sol';
import './interfaces/IRCLState.sol';

/**
 * @title RCLState
 * @author Atlendis Labs
 * @notice Implementation of the IRCLState
 *         Contains the core storage of the pool and shared methods accross the modules
 */
abstract contract RCLState is IRCLState, Managed, ReentrancyGuard {
    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    // pool configuration
    uint256 internal immutable LOAN_DURATION;
    uint256 internal immutable REPAYMENT_PERIOD;
    uint256 internal immutable MIN_RATE;
    uint256 internal immutable MAX_RATE;
    uint256 internal immutable RATE_SPACING;
    uint256 internal immutable LATE_REPAYMENT_FEE_RATE;
    uint256 public maxBorrowableAmount;
    uint256 public minDepositAmount;
    uint256 public freezePeriod;
    bool public rolloverActive;
    bool public earlyRepayActive;
    bool public exitActive;

    // constants
    uint256 public immutable ONE;
    uint256 constant RAY = 1e27;

    // pool extensions
    IPoolCustodian public immutable CUSTODIAN;
    IFeesController public FEES_CONTROLLER;
    address internal immutable TOKEN;

    // pool status
    uint256 public totalBorrowed;
    uint256 public totalToBeRepaid;
    DataTypes.Loan public currentLoan;
    DataTypes.PoolPhase public poolPhase;

    // accounting
    mapping(uint256 => DataTypes.Tick) public ticks;
    mapping(uint256 => DataTypes.Loan) public loans;

    /*//////////////////////////////////////////////////////////////
                                CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor - Initialize parametrization
     * @param _rolesManager Address of the roles manager contract
     * @param custodian Address of the custodian contract
     * @param feesController Address of the fees controller contract
     * @param parametersConfig Other Configurations
     */
    constructor(
        address _rolesManager,
        IPoolCustodian custodian,
        IFeesController feesController,
        bytes memory parametersConfig
    ) Managed(_rolesManager) ReentrancyGuard() {
        RCLValidation.validateDeployment(parametersConfig);

        poolPhase = DataTypes.PoolPhase.OPEN;

        (
            maxBorrowableAmount,
            MIN_RATE,
            MAX_RATE,
            RATE_SPACING,
            REPAYMENT_PERIOD,
            LOAN_DURATION,
            LATE_REPAYMENT_FEE_RATE,
            minDepositAmount
        ) = abi.decode(parametersConfig, (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256));

        (address token, uint256 decimals) = custodian.getTokenConfiguration();
        TOKEN = token;
        ONE = 10 ** decimals;
        CUSTODIAN = custodian;
        FEES_CONTROLLER = feesController;
        // @dev unchecked is used as rate variable in loop is safe to not overflow
        unchecked {
            for (uint256 rate = MIN_RATE; rate <= MAX_RATE; rate += RATE_SPACING) {
                ticks[rate].yieldFactor = RAY;
                /// @dev the first loan gets an ID of one.
                /// Hence the endOfPriorLoanYieldFactor for genesis deposits is never set but is theoertically ONE
                ticks[rate].tickLoanData[0].endOfLoanYieldFactor = RAY;
            }
        }
        FundsTransfer.approve(token, address(custodian), type(uint256).max);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLState
     */
    function getLoanDuration() public view returns (uint256 loanDuration) {
        return LOAN_DURATION;
    }

    /**
     * @inheritdoc IRCLState
     */
    function getMaturity() public view returns (uint256 maturity) {
        return currentLoan.maturity;
    }

    /**
     * @inheritdoc IRCLState
     */
    function getEpoch(
        uint256 rate,
        uint256 epochId
    )
        public
        view
        returns (
            uint256 deposited,
            uint256 borrowed,
            uint256 accruals,
            uint256 loanId,
            bool isBaseEpoch,
            uint256 precedingLoanId,
            uint256 positionsCount
        )
    {
        DataTypes.Tick storage tick = ticks[rate];
        borrowed = tick.epochs[epochId].borrowed;
        accruals = tick.epochs[epochId].accruals;
        deposited = tick.epochs[epochId].deposited;
        loanId = tick.epochs[epochId].loanId;
        isBaseEpoch = tick.epochs[epochId].isBaseEpoch;
        precedingLoanId = tick.epochs[epochId].precedingLoanId;
        positionsCount = tick.epochs[epochId].positionsCount;
    }

    function getTickLoanData(
        uint256 rate,
        uint256 loanId
    ) public view returns (uint256 endOfLoanYieldFactor, uint256 loanStartEpochId) {
        DataTypes.Tick storage tick = ticks[rate];
        endOfLoanYieldFactor = tick.tickLoanData[loanId].endOfLoanYieldFactor;
        loanStartEpochId = tick.tickLoanData[loanId].loanStartEpochId;
    }

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Allow only if the pool phase is the expected one
     * @param expectedPhase Expected phase
     */
    modifier onlyInPhase(DataTypes.PoolPhase expectedPhase) {
        _onlyInPhase(expectedPhase);
        _;
    }

    function _onlyInPhase(DataTypes.PoolPhase expectedPhase) internal view {
        if (poolPhase != expectedPhase) revert RevolvingCreditLineErrors.RCL_INVALID_PHASE();
    }

    /**
     * @dev Allow only if the pool phase is not the target one
     * @param excludedPhase Excluded phase
     */
    modifier notInPhase(DataTypes.PoolPhase excludedPhase) {
        _notInPhase(excludedPhase);
        _;
    }

    function _notInPhase(DataTypes.PoolPhase excludedPhase) internal view {
        if (poolPhase == excludedPhase) revert RevolvingCreditLineErrors.RCL_INVALID_PHASE();
    }
}
