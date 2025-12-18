// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import {ERC721 as SolmateERC721} from 'solmate/tokens/ERC721.sol';

import '../../../libraries/FixedPointMathLib.sol';
import '../libraries/DataTypes.sol';
import '../libraries/Errors.sol';
import '../libraries/LenderLogic.sol';
import './interfaces/IRCLLenders.sol';
import './RCLState.sol';

/**
 * @title RCLenders
 * @author Atlendis Labs
 * @notice Implementation of the IRCLenders
 *         Lenders module of the RCL product
 *         Positions are created according to associated ERC721 token
 */
abstract contract RCLLenders is IRCLLenders, RCLState, SolmateERC721 {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    mapping(uint256 => DataTypes.Position) public positions;
    uint256 internal nextPositionId;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Constructor - Initialize parametrization
     * @param name Address of the roles manager contract
     * @param symbol Address of the custodian contract
     */
    constructor(string memory name, string memory symbol) SolmateERC721(name, symbol) {
        FixedPointMathLib.setDenominator(ONE);
    }

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to borrower only
     */
    modifier onlyLender() {
        _onlyLender();
        _;
    }

    function _onlyLender() internal view {
        if (!rolesManager.isLender(msg.sender)) revert RevolvingCreditLineErrors.RCL_ONLY_LENDER();
    }

    /*//////////////////////////////////////////////////////////////
                               VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Implementation of the ERC721 token URI
     */
    function tokenURI(uint256) public pure override returns (string memory) {
        return '';
    }

    /*//////////////////////////////////////////////////////////////
                            EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLLenders
     */
    function deposit(
        uint256 rate,
        uint256 amount,
        address to
    ) external onlyLender onlyInPhase(DataTypes.PoolPhase.OPEN) nonReentrant returns (uint256 positionId) {
        validateDeposit(amount, to, rate);

        CUSTODIAN.deposit(amount, msg.sender);
        LenderLogic.deposit(ticks[rate], currentLoan, amount);

        positionId = nextPositionId++;

        positions[positionId] = DataTypes.Position({
            baseDeposit: amount,
            rate: rate,
            epochId: ticks[rate].currentEpochId,
            creationTimestamp: block.timestamp,
            optOutLoanId: 0,
            detachLoanId: 0,
            detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
            reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
        });

        // minting the position has to be done in last to avoid reentrancy issues when calling the on transfer hook
        _safeMint(to, positionId);

        emit Deposited(positionId, to, amount, rate, ticks[rate].currentEpochId);
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function updateRate(
        uint256 positionId,
        uint256 newRate
    ) external onlyLender onlyLoanNotInFreezePeriod(positionId) onlyInPhase(DataTypes.PoolPhase.OPEN) {
        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

        if (msg.sender != ownerOf(positionId)) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();
        validateDepositRate(newRate);

        uint256 movedAmount;
        if (currentLoan.maturity > 0 && position.reconfigured.depositLoanId > currentLoan.id) {
            movedAmount = LenderLogic.updateRateReconfigured({
                position: position,
                tick: tick,
                newTick: ticks[newRate],
                newRate: newRate
            });
        } else {
            validateUpdateRate(tick, positionId, referenceLoan, currentLoan);
            movedAmount = LenderLogic.updateRate({
                position: position,
                tick: tick,
                newTick: ticks[newRate],
                referenceLoan: referenceLoan,
                currentLoan: currentLoan,
                newRate: newRate
            });
        }
        emit RateUpdated(positionId, newRate, movedAmount);
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function withdraw(
        uint256 positionId,
        uint256 amountToWithdraw
    )
        public
        onlyLoanNotInFreezePeriod(positionId)
        notInPhase(DataTypes.PoolPhase.NON_STANDARD)
        nonReentrant
        returns (uint256 withdrawnAmount, uint256 fees)
    {
        address positionOwner = ownerOf(positionId);
        if (rolesManager.isLender(positionOwner)) {
            if (msg.sender != positionOwner) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();
        } else {
            // this handles the case where a lender has its permission revoked by governance because of compliance reasons
            // the lender cannot keep on interacting with the pool, governance can force a withdraw in place of the lender
            if (!rolesManager.isGovernance(msg.sender))
                revert RevolvingCreditLineErrors.RCL_FORCE_WITHDRAW_ONLY_GOVERNANCE();
        }

        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

        LenderLogic.validateWithdraw(position, tick, referenceLoan, currentLoan, amountToWithdraw, minDepositAmount);

        withdrawnAmount = LenderLogic.withdraw(tick, position, amountToWithdraw, referenceLoan, currentLoan);

        fees = FEES_CONTROLLER.registerWithdrawalFees(withdrawnAmount);
        withdrawnAmount = withdrawnAmount - fees;
        FundsTransfer.chargedWithdraw({
            token: TOKEN,
            custodian: CUSTODIAN,
            recipient: positionOwner,
            amount: withdrawnAmount,
            fees: fees
        });

        // burning the position has to be done after state changes to avoid reentrancy issues when calling the on transfer hook
        if (amountToWithdraw == type(uint256).max || position.optOutLoanId > 0) burn(positionId);

        emit Withdrawn(positionId, amountToWithdraw, withdrawnAmount, fees);
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function detach(
        uint256 positionId
    )
        public
        onlyLender
        onlyLoanNotInFreezePeriod(positionId)
        notInPhase(DataTypes.PoolPhase.NON_STANDARD)
        returns (uint256 withdrawnAmount, uint256 fees)
    {
        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

        address positionOwner = ownerOf(positionId);
        LenderLogic.validateDetach(tick, position, referenceLoan, currentLoan, minDepositAmount, positionOwner);

        uint256 unborrowedAmount = LenderLogic.detach(tick, position, referenceLoan, currentLoan);

        fees = FEES_CONTROLLER.registerWithdrawalFees(unborrowedAmount);
        withdrawnAmount = unborrowedAmount - fees;
        FundsTransfer.chargedWithdraw({
            token: TOKEN,
            custodian: CUSTODIAN,
            recipient: msg.sender,
            amount: withdrawnAmount,
            fees: fees
        });

        emit Detached(positionId, withdrawnAmount, fees);
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function optOut(
        uint256 positionId
    ) external onlyLender onlyLoanNotInFreezePeriod(positionId) onlyInPhase(DataTypes.PoolPhase.OPEN) {
        if (ownerOf(positionId) != msg.sender) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();

        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage tick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

        LenderLogic.validateOptOut(tick, position, referenceLoan, currentLoan);

        LenderLogic.optOut({tick: tick, position: position, referenceLoan: referenceLoan, currentLoan: currentLoan});

        emit OptedOut(positionId, currentLoan.id);
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function exit(
        uint256 positionId,
        uint256 borrowedAmountToExit
    )
        public
        onlyLender
        onlyLoanNotInFreezePeriod(positionId)
        onlyInPhase(DataTypes.PoolPhase.OPEN)
        nonReentrant
        returns (uint256 withdrawnAmount, uint256 fees)
    {
        if (!exitActive) revert RevolvingCreditLineErrors.RCL_EXIT_NOT_ACTIVE();
        if (ownerOf(positionId) != msg.sender) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();

        uint256 borrowedAmount;
        uint256 unborrowedAmount;
        {
            DataTypes.Position storage position = positions[positionId];
            DataTypes.Tick storage tick = ticks[position.rate];
            DataTypes.Loan storage referenceLoan = getPositionLoan(position, tick);

            LenderLogic.validateExit({
                position: position,
                tick: tick,
                referenceLoan: referenceLoan,
                currentLoan: currentLoan,
                borrowedAmountToExit: borrowedAmountToExit,
                minDepositAmount: minDepositAmount
            });

            // compute position values to exit over other ticks
            uint256 futureValueOfBorrowedAmount;
            uint256 realizedInterests;
            (futureValueOfBorrowedAmount, realizedInterests, borrowedAmount, unborrowedAmount) = LenderLogic
                .prepareExit(tick, position, borrowedAmountToExit, referenceLoan, currentLoan);

            (uint256 totalBorrowedFromTicks, uint256 totalAccrualsInterests) = LenderLogic.exit(
                ticks,
                currentLoan,
                futureValueOfBorrowedAmount,
                realizedInterests,
                MIN_RATE,
                MAX_RATE,
                RATE_SPACING
            );

            withdrawnAmount = totalBorrowedFromTicks + unborrowedAmount - totalAccrualsInterests;
            fees = FEES_CONTROLLER.registerExitFees(withdrawnAmount, currentLoan.maturity - block.timestamp);
        }
        withdrawnAmount = withdrawnAmount - fees;
        if (borrowedAmountToExit == type(uint256).max) {
            burn(positionId);
            emit Exited(positionId, true, unborrowedAmount, borrowedAmount, withdrawnAmount, fees);
        } else {
            emit Exited(positionId, false, unborrowedAmount, borrowedAmount, withdrawnAmount, fees);
        }

        FundsTransfer.chargedWithdraw({
            token: TOKEN,
            custodian: CUSTODIAN,
            recipient: msg.sender,
            amount: withdrawnAmount,
            fees: fees
        });
    }

    /**
     * @inheritdoc IRCLLenders
     */
    function reconfigure(
        uint256 positionId,
        uint256 rate,
        uint256 amount
    ) external onlyLender onlyInPhase(DataTypes.PoolPhase.OPEN) nonReentrant returns (uint256 newPositionId) {
        if (ownerOf(positionId) != msg.sender) revert RevolvingCreditLineErrors.RCL_ONLY_OWNER();

        DataTypes.Position storage position = positions[positionId];
        DataTypes.Tick storage originTick = ticks[position.rate];
        DataTypes.Loan storage referenceLoan = getPositionLoan(position, originTick);

        validateDepositRate(rate);
        LenderLogic.validateReconfigure(originTick, position, referenceLoan, currentLoan, amount, minDepositAmount);
        if (position.rate == rate) revert RevolvingCreditLineErrors.RCL_RECONFIGURE_SAME_RATE();

        LenderLogic.optOut({
            tick: originTick,
            position: position,
            referenceLoan: referenceLoan,
            currentLoan: currentLoan
        });
        position.reconfigured.reconfiguredAmount = amount;
        DataTypes.Tick storage targetTick = ticks[rate];
        targetTick.newEpochsAmounts.reconfigured += amount;
        targetTick.baseEpochsAmounts.reconfiguredPositionsCount++;

        newPositionId = nextPositionId++;
        positions[newPositionId] = DataTypes.Position({
            baseDeposit: amount,
            rate: rate,
            epochId: 0,
            creationTimestamp: block.timestamp,
            optOutLoanId: 0,
            detachLoanId: 0,
            detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
            reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: currentLoan.id + 1, reconfiguredAmount: 0})
        });
        _safeMint(msg.sender, newPositionId);

        emit Reconfigured(positionId, newPositionId, msg.sender, amount, rate);
    }

    /*//////////////////////////////////////////////////////////////
                            VALIDATION
    //////////////////////////////////////////////////////////////*/

    function validateDeposit(uint256 amount, address to, uint256 rate) internal view {
        if (amount < minDepositAmount) revert RevolvingCreditLineErrors.RCL_DEPOSIT_AMOUNT_TOO_LOW();
        if (!rolesManager.isLender(to)) revert RevolvingCreditLineErrors.RCL_ONLY_LENDER();
        validateDepositRate(rate);
    }

    function validateUpdateRate(
        DataTypes.Tick storage tick,
        uint256 positionId,
        DataTypes.Loan storage referenceLoan,
        DataTypes.Loan storage _currentLoan
    ) internal view {
        DataTypes.Position storage position = positions[positionId];

        if (position.optOutLoanId > 0) revert RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT();
        LenderLogic.validateWithdraw({
            position: position,
            tick: tick,
            referenceLoan: referenceLoan,
            currentLoan: _currentLoan,
            amountToWithdraw: type(uint256).max,
            minDepositAmount: minDepositAmount
        });
    }

    /**
     * @notice Validation of the input deposit rate
     * @dev Used for both deposit and update rate actions
     * @param rate Rate to be validated
     */
    function validateDepositRate(uint256 rate) internal view {
        if (rate < MIN_RATE) revert RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MIN_RATE();
        if (rate > MAX_RATE) revert RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MAX_RATE();
        if ((rate - MIN_RATE) % RATE_SPACING != 0) revert RevolvingCreditLineErrors.RCL_INVALID_RATE_SPACING();
    }

    /*//////////////////////////////////////////////////////////////
                            HELPERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Returns the reference loan of a position
     * If the position has been detached, the reference loan is the detach loan
     * Otherwise it's the first loan when the position was borrowed
     * @param position Target position
     * @param tick Target tick
     * @return loan Position reference loan
     */
    function getPositionLoan(
        DataTypes.Position storage position,
        DataTypes.Tick storage tick
    ) internal view returns (DataTypes.Loan storage loan) {
        uint256 loanId = position.detachLoanId > 0 ? position.detachLoanId : tick.epochs[position.epochId].loanId;
        loan = loans[loanId];
    }

    /**
     * @notice Burns the position and deletes its corresponding data
     * @param positionId ID of the position to burn
     */
    function burn(uint256 positionId) internal {
        _burn(positionId);
        delete positions[positionId];
    }

    /*//////////////////////////////////////////////////////////////
                          TRANSFER OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev See {IERC721-transferFrom}.
     * Bear in mind that `safeTransferFrom` methods are internally using `transferFrom`, hence restrictions are also applied on these methods
     */
    function transferFrom(address from, address to, uint256 tokenId) public override {
        if (!rolesManager.isOperator(msg.sender)) revert RevolvingCreditLineErrors.RCL_ONLY_OPERATOR();
        super.transferFrom(from, to, tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Allow only if loan is not in freeze period
     * Does not apply to positions that were opted out in a previous loan
     * @param positionId id of the position
     */
    modifier onlyLoanNotInFreezePeriod(uint256 positionId) {
        _onlyLoanNotInFreezePeriod(positionId);
        _;
    }

    function _onlyLoanNotInFreezePeriod(uint256 positionId) internal view {
        uint256 optOutLoanId = positions[positionId].optOutLoanId;
        if (optOutLoanId > 0 && optOutLoanId != currentLoan.id) return;
        if (
            freezePeriod > 0 &&
            currentLoan.maturity > 0 &&
            block.timestamp > currentLoan.maturity - freezePeriod &&
            block.timestamp <= currentLoan.maturity
        ) revert RevolvingCreditLineErrors.RCL_LOAN_IN_ROLLOVER_PERIOD();
    }
}
