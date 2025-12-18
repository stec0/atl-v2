// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';

import './interfaces/ICentralFeesController.sol';
import '../custodian/IPoolCustodian.sol';
import '../roles-manager/Managed.sol';
import '../../interfaces/IPool.sol';
import '../../libraries/FixedPointMathLib.sol';

/**
 * @title CentralFeesController
 * @author Atlendis Labs
 * @notice Contract responsible for gathering protocol fees from users for a number of different pools
 * Allows governance to nominate a partner that has the right to withdraw a share of the fees
 * Allows governance to set the fees rate dynamically
 */
contract CentralFeesController is ICentralFeesController, Managed {
    using FixedPointMathLib for uint256;
    using SafeERC20 for ERC20;

    /*//////////////////////////////////////////////////////////////
                             ERRORS
    //////////////////////////////////////////////////////////////*/

    error FC_ONLY_POOL(); // Function can only be called by the pool
    error FC_POOL_ALREADY_INITIALIZED(); // Function can only be called when the pool has not been initialized
    error FC_ONLY_GOVERNANCE_OR_FACTORY(); // Function can only be called by governance or factory
    error FC_ONLY_PARTNER(); // Function can only be called by partner
    error FC_INVALID_PARTNER(); // Partner address cannot be 0
    error FC_INVALID_FEE_RATE(); // Fee rate cannot be equal or above 100%
    error FC_INVALID_INFLECTION_THRESHOLD(); // Inflection threshold cannot be over full loan time

    /*//////////////////////////////////////////////////////////////
                             STORAGE
    //////////////////////////////////////////////////////////////*/

    mapping(address => PoolFeesData) public poolFeesData;

    address[] public poolTokens;
    mapping(address => bool) public poolTokensExist;

    // Fees mapping - token address => fees amount
    mapping(address => uint256) public governanceFees;
    mapping(address => uint256) public partnerFees;

    address public partner;
    uint256 public partnerFeeShare;

    /**
     * @dev Constructor
     * @param rolesManager Roles manager contract
     **/
    constructor(IRolesManager rolesManager) Managed(address(rolesManager)) {}

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to an existing pool
     */
    modifier onlyPool() {
        if (poolFeesData[msg.sender].ONE == 0) revert FC_ONLY_POOL();
        _;
    }

    /**
     * @dev Restrict the sender to the protocol partner
     */
    modifier onlyPartner() {
        if (msg.sender != partner) revert FC_ONLY_PARTNER();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                                VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IFeesController
     */
    function getInterestFeesRate() external view onlyPool returns (uint256 interestFeesRate) {
        interestFeesRate = poolFeesData[msg.sender].INTEREST_FEES_RATE;
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function getInterestFeesRate(address pool) external view returns (uint256 interestFeesRate) {
        interestFeesRate = poolFeesData[pool].INTEREST_FEES_RATE;
    }

    /**
     * @inheritdoc IFeesController
     */
    function getBorrowingFeesRate() external view onlyPool returns (uint256 borrowingFeesRate) {
        borrowingFeesRate = poolFeesData[msg.sender].BORROWING_FEES_RATE;
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function getBorrowingFeesRate(address pool) external view returns (uint256 borrowingFeesRate) {
        borrowingFeesRate = poolFeesData[pool].BORROWING_FEES_RATE;
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function getTotalFeesAvailableForTokenGovernance(address token) external view returns (uint256 fees) {
        return governanceFees[token];
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function getTotalFeesAvailableForTokenPartner(address token) external view returns (uint256 fees) {
        return partnerFees[token];
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function getTotalFeesInPool(address pool) public view returns (uint256 fees) {
        return poolFeesData[pool].feesInPool;
    }

    /**
     * @inheritdoc IFeesController
     * @dev This function is to be called by pool contracts and is written this way to keep interface unchanged
     */
    function getDueFees(address) external view onlyPool returns (uint256 fees) {
        return getTotalFeesInPool(msg.sender);
    }

    /**
     * @inheritdoc IFeesController
     * @dev the purpose of this function is to prevent introducing breaking changes and preserve backward compatiblity
     */
    function getManagedPool() external view onlyPool returns (address managedPool) {
        return msg.sender;
    }

    /*//////////////////////////////////////////////////////////////
                             FEES REGISTRATION
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IFeesController
     * @dev Withdrawal fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerWithdrawalFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulUp(poolFeesData[msg.sender].WITHDRAWAL_FEES_RATE, poolFeesData[msg.sender].ONE);
        poolFeesData[msg.sender].feesInPool += fees;

        emit WithdrawalFeesRegistered(msg.sender, poolFeesData[msg.sender].TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Exit fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerExitFees(uint256 amount, uint256 timeUntilMaturity) external onlyPool returns (uint256 fees) {
        uint256 loanAdvancement = (poolFeesData[msg.sender].ONE *
            (poolFeesData[msg.sender].LOAN_DURATION - timeUntilMaturity)) / poolFeesData[msg.sender].LOAN_DURATION;
        uint256 actualRate = 0;
        if (loanAdvancement >= poolFeesData[msg.sender].EXIT_FEES_INFLECTION_THRESHOLD) {
            actualRate =
                poolFeesData[msg.sender].EXIT_FEES_INFLEXION_RATE +
                (poolFeesData[msg.sender].EXIT_FEES_MAX_RATE - poolFeesData[msg.sender].EXIT_FEES_INFLEXION_RATE)
                    .mul(
                        loanAdvancement - poolFeesData[msg.sender].EXIT_FEES_INFLECTION_THRESHOLD,
                        poolFeesData[msg.sender].ONE
                    )
                    .div(
                        poolFeesData[msg.sender].ONE - poolFeesData[msg.sender].EXIT_FEES_INFLECTION_THRESHOLD,
                        poolFeesData[msg.sender].ONE
                    );
        } else {
            actualRate =
                poolFeesData[msg.sender].EXIT_FEES_MIN_RATE +
                (poolFeesData[msg.sender].EXIT_FEES_INFLEXION_RATE - poolFeesData[msg.sender].EXIT_FEES_MIN_RATE)
                    .mul(loanAdvancement, poolFeesData[msg.sender].ONE)
                    .div(poolFeesData[msg.sender].EXIT_FEES_INFLECTION_THRESHOLD, poolFeesData[msg.sender].ONE);
        }
        fees = amount.mulUp(actualRate, poolFeesData[msg.sender].ONE);
        poolFeesData[msg.sender].feesInPool += fees;

        emit ExitFeesRegistered(msg.sender, poolFeesData[msg.sender].TOKEN, fees, actualRate);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Borrowing fees are rounded up, the rounding direction does not impact internal accounting
     */
    function registerBorrowingFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulUp(poolFeesData[msg.sender].BORROWING_FEES_RATE, poolFeesData[msg.sender].ONE);
        poolFeesData[msg.sender].feesInPool += fees;

        emit BorrowingFeesRegistered(msg.sender, poolFeesData[msg.sender].TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     * @dev Repayment fees are rounded down to maximize amounts within the protocol and prevent underflows when withdrawing
     */
    function registerInterestFees(uint256 amount) external onlyPool returns (uint256 fees) {
        fees = amount.mulDown(poolFeesData[msg.sender].INTEREST_FEES_RATE, poolFeesData[msg.sender].ONE);
        poolFeesData[msg.sender].feesInPool += fees;

        emit InterestFeesRegistered(msg.sender, poolFeesData[msg.sender].TOKEN, fees);
    }

    /**
     * @inheritdoc IFeesController
     */
    function pullDueFees(address) external onlyPool {
        uint256 fees = poolFeesData[msg.sender].feesInPool;
        address token = poolFeesData[msg.sender].TOKEN;

        poolFeesData[msg.sender].feesInPool = 0;
        ERC20(token).safeTransferFrom(address(msg.sender), address(this), fees);
        uint256 shareFeesPartner = fees.mulUp(partnerFeeShare, poolFeesData[msg.sender].ONE);

        governanceFees[token] += fees - shareFeesPartner;
        partnerFees[token] += shareFeesPartner;

        emit DueFeesPulled(msg.sender, token, fees - shareFeesPartner, shareFeesPartner);
    }

    /*//////////////////////////////////////////////////////////////
                             FEES WITHDRAWAL
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ICentralFeesController
     */
    function withdrawGovernanceFees(address to) external onlyGovernance {
        for (uint256 i; i < poolTokens.length; i++) {
            if (governanceFees[poolTokens[i]] > 0) {
                _withdrawGovernanceFeesForToken(poolTokens[i], to);
            }
        }
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function withdrawGovernanceFeesForToken(address token, address to) external onlyGovernance {
        _withdrawGovernanceFeesForToken(token, to);
    }

    /**
     * @notice Internal function to withdraw governance fees for a specific token
     * @param token Token to withdraw the fees for
     * @param to Address to which the token are sent
     */
    function _withdrawGovernanceFeesForToken(address token, address to) internal {
        uint256 feesToWithdrawInToken = governanceFees[token];
        if (feesToWithdrawInToken > 0) {
            governanceFees[token] = 0;
            emit GovernanceFeesWithdrawn(token, feesToWithdrawInToken, to);
            ERC20(token).safeTransfer(to, feesToWithdrawInToken);
        }
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function withdrawPartnerFees(address to) external onlyPartner {
        for (uint256 i; i < poolTokens.length; i++) {
            if (partnerFees[poolTokens[i]] > 0) _withdrawPartnerFeesForToken(poolTokens[i], to);
        }
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function withdrawPartnerFeesForToken(address token, address to) external onlyPartner {
        _withdrawPartnerFeesForToken(token, to);
    }

    /**
     * @notice Internal function to withdraw partner fees for a specific token
     * @param token Token to withdraw the fees for
     * @param to Address to which the token are sent
     */
    function _withdrawPartnerFeesForToken(address token, address to) internal {
        uint256 feesToWithdrawInToken = partnerFees[token];
        if (feesToWithdrawInToken > 0) {
            partnerFees[token] = 0;
            emit PartnerFeesWithdrawn(token, feesToWithdrawInToken, to);
            ERC20(token).safeTransfer(to, feesToWithdrawInToken);
        }
    }

    /*//////////////////////////////////////////////////////////////
                              GOVERNANCE
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ICentralFeesController
     */
    function initializePool(bytes memory feesControllerConfig, address poolAddress) public {
        if (!(rolesManager.isGovernance(msg.sender) || rolesManager.isProductFactory(msg.sender)))
            revert FC_ONLY_GOVERNANCE_OR_FACTORY();
        if (poolFeesData[poolAddress].ONE != 0) revert FC_POOL_ALREADY_INITIALIZED();

        (
            uint256 withdrawalFeesRate,
            uint256 exitFeesInflectionThreshold,
            uint256 exitFeesMinRate,
            uint256 exitFeesInflectionRate,
            uint256 exitFeesMaxRate,
            uint256 borrowingFeesRate,
            uint256 interestFeesRate
        ) = abi.decode(feesControllerConfig, (uint256, uint256, uint256, uint256, uint256, uint256, uint256));

        IPool pool = IPool(poolAddress);
        (poolFeesData[poolAddress].TOKEN, ) = IPoolCustodian(pool.CUSTODIAN()).getTokenConfiguration();
        poolFeesData[poolAddress].ONE = 10 ** ERC20(poolFeesData[poolAddress].TOKEN).decimals();
        poolFeesData[poolAddress].LOAN_DURATION = pool.getLoanDuration();

        poolFeesData[poolAddress].WITHDRAWAL_FEES_RATE = withdrawalFeesRate;
        poolFeesData[poolAddress].EXIT_FEES_INFLECTION_THRESHOLD = exitFeesInflectionThreshold;
        poolFeesData[poolAddress].EXIT_FEES_MIN_RATE = exitFeesMinRate;
        poolFeesData[poolAddress].EXIT_FEES_INFLEXION_RATE = exitFeesInflectionRate;
        poolFeesData[poolAddress].EXIT_FEES_MAX_RATE = exitFeesMaxRate;
        poolFeesData[poolAddress].BORROWING_FEES_RATE = borrowingFeesRate;
        poolFeesData[poolAddress].INTEREST_FEES_RATE = interestFeesRate;

        if (!poolTokensExist[poolFeesData[poolAddress].TOKEN]) {
            poolTokensExist[poolFeesData[poolAddress].TOKEN] = true;
            poolTokens.push(poolFeesData[poolAddress].TOKEN);
        }

        emit PoolInitialized(poolAddress);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setPartner(address newPartner) public onlyGovernance {
        if (newPartner == address(0)) revert FC_INVALID_PARTNER();

        partner = newPartner;

        emit PartnerSet(newPartner);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setPartnerFeeShare(uint256 partnerFeeShareInPercent) public onlyGovernance {
        partnerFeeShare = partnerFeeShareInPercent;

        emit PartnerFeeShareSet(partnerFeeShareInPercent);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setWithdrawalFeesRate(address pool, uint256 withdrawalFeeRate) public onlyGovernance {
        if (withdrawalFeeRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].WITHDRAWAL_FEES_RATE = withdrawalFeeRate;
        emit WithdrawalFeesSet(pool, withdrawalFeeRate);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setExitFeesInflectionThreshold(address pool, uint256 exitFeesInflectionThreshold) public onlyGovernance {
        if (exitFeesInflectionThreshold >= poolFeesData[pool].ONE) revert FC_INVALID_INFLECTION_THRESHOLD();
        poolFeesData[pool].EXIT_FEES_INFLECTION_THRESHOLD = exitFeesInflectionThreshold;
        emit ExitFeesInflectionThresholdSet(pool, exitFeesInflectionThreshold);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setExitFeesInflectionRate(address pool, uint256 exitFeesInflectionRate) public onlyGovernance {
        if (exitFeesInflectionRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].EXIT_FEES_INFLEXION_RATE = exitFeesInflectionRate;
        emit ExitFeesInflectionRateSet(pool, exitFeesInflectionRate);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setExitFeesMinRate(address pool, uint256 exitFeesMinRate) public onlyGovernance {
        if (exitFeesMinRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].EXIT_FEES_MIN_RATE = exitFeesMinRate;
        emit ExitFeesMinRateSet(pool, exitFeesMinRate);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setExitFeesMaxRate(address pool, uint256 exitFeesMaxRate) public onlyGovernance {
        if (exitFeesMaxRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].EXIT_FEES_MAX_RATE = exitFeesMaxRate;
        emit ExitFeesMaxRateSet(pool, exitFeesMaxRate);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setBorrowingFeesRate(address pool, uint256 borrowingFeesRate) public onlyGovernance {
        if (borrowingFeesRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].BORROWING_FEES_RATE = borrowingFeesRate;
        emit BorrowingFeesRateSet(pool, borrowingFeesRate);
    }

    /**
     * @inheritdoc ICentralFeesController
     */
    function setInterestFeesRate(address pool, uint256 interestFeesRate) public onlyGovernance {
        if (interestFeesRate >= poolFeesData[pool].ONE) revert FC_INVALID_FEE_RATE();
        poolFeesData[pool].INTEREST_FEES_RATE = interestFeesRate;
        emit InterestFeesRateSet(pool, interestFeesRate);
    }
}
