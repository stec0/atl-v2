// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import {ERC721 as SolmateERC721} from 'solmate/tokens/ERC721.sol';

import '../../../../libraries/FixedPointMathLib.sol';
import './../libraries/LoanTypes.sol';
import './../libraries/LoanLogic.sol';
import '../interfaces/ILoanLender.sol';
import './LoanState.sol';

/**
 * @title LoanLender
 * @author Atlendis Labs
 * @notice Implementation of the ILoanLender
 *         Lenders module of the Loan product
 *         Positions are created according to associated ERC721 token
 */
abstract contract LoanLender is LoanState, SolmateERC721, ILoanLender {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;
    using LoanLogic for LoanTypes.Tick;

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    mapping(uint256 => LoanTypes.Position) public positions;

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @param name ERC721 name of the positions
     * @param symbol ERC721 symbol of the positions
     */
    constructor(string memory name, string memory symbol) SolmateERC721(name, symbol) {
        FixedPointMathLib.setDenominator(ONE);
    }

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Restrict the sender to lender only
     */
    modifier onlyLender() {
        _onlyLender();
        _;
    }

    function _onlyLender() internal view {
        if (!rolesManager.isLender(msg.sender)) revert LoanErrors.LOAN_ONLY_LENDER();
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev Implementation of the ERC721 token URI
     * TODO: revisit in #115
     */
    function tokenURI(uint256) public pure override returns (string memory) {
        return '';
    }

    /*//////////////////////////////////////////////////////////////
                           EXTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc ILoanLender
     */
    function deposit(uint256 rate, uint256 amount, address to) external onlyLender returns (uint256 positionId) {
        if (
            poolPhase != LoanTypes.PoolPhase.BOOK_BUILDING ||
            block.timestamp > BOOK_BUILDING_PHASE_START_TIMESTAMP + BOOK_BUILDING_PERIOD_DURATION
        ) revert LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE();

        if (amount < minDepositAmount) revert LoanErrors.LOAN_DEPOSIT_AMOUNT_TOO_LOW();

        validateRate(rate);

        ticks[rate].depositToTick(amount);
        positionId = nextPositionId++;
        deposits += amount;
        _safeMint(to, positionId);
        positions[positionId] = LoanTypes.Position({
            depositedAmount: amount,
            rate: rate,
            depositBlockNumber: block.number,
            hasPartiallyWithdrawn: false,
            numberOfPaymentsWithdrawn: 0
        });

        CUSTODIAN.deposit(amount, msg.sender);

        emit Deposited(positionId, to, rate, amount);
    }

    /**
     * @inheritdoc ILoanLender
     */
    function updateRate(uint256 positionId, uint256 rate) external onlyLender {
        if (ownerOf(positionId) != msg.sender) revert LoanErrors.LOAN_MGMT_ONLY_OWNER();
        if (
            poolPhase != LoanTypes.PoolPhase.BOOK_BUILDING ||
            block.timestamp > BOOK_BUILDING_PHASE_START_TIMESTAMP + BOOK_BUILDING_PERIOD_DURATION
        ) revert LoanErrors.LOAN_ALLOWED_ONLY_BOOK_BUILDING_PHASE();

        validateRate(rate);

        uint256 oldRate = positions[positionId].rate;
        ticks[oldRate].updateTicksDeposit(ticks[rate], positions[positionId].depositedAmount);
        positions[positionId].rate = rate;

        emit RateUpdated(positionId, msg.sender, oldRate, rate);
    }

    /**
     * @inheritdoc ILoanLender
     */
    function withdraw(uint256 positionId) external {
        validateWithdraw(positionId);

        LoanTypes.Position storage position = positions[positionId];
        LoanTypes.Tick storage tick = ticks[position.rate];

        uint256 withdrawable;
        uint256 earnings;
        if (poolPhase == LoanTypes.PoolPhase.BOOK_BUILDING) {
            withdrawable = LoanLogic.getPositionRepartitionBookBuildingPhase(position.depositedAmount);
            tick.depositedAmount -= withdrawable;
            deposits -= withdrawable;
        }
        if (poolPhase == LoanTypes.PoolPhase.ISSUED) {
            if (!position.hasPartiallyWithdrawn) {
                (withdrawable, ) = tick.getPositionRepartitionNonStandardPhaseOrIssuedPhase(
                    position.depositedAmount,
                    position.hasPartiallyWithdrawn
                );
                if (tick.borrowedAmount > 0 && tick.borrowedAmount < tick.depositedAmount) {
                    position.hasPartiallyWithdrawn = true;
                }
            }

            (uint256 totalWithdrawablePayments, uint256 earningsSubjectToFees) = tick.getWithdrawablePayments(
                position,
                paymentsDoneCount
            );
            earnings = earningsSubjectToFees;
            withdrawable += totalWithdrawablePayments;
            position.numberOfPaymentsWithdrawn = paymentsDoneCount;
        }
        if (poolPhase == LoanTypes.PoolPhase.CANCELLED) {
            withdrawable = tick.getPositionRepartitionCancelledPhase(position.depositedAmount);
        }
        if (poolPhase == LoanTypes.PoolPhase.REPAID) {
            withdrawable = tick.getPositionRepartitionRepaidPhase(
                position.depositedAmount,
                position.hasPartiallyWithdrawn
            );
            (uint256 totalWithdrawablePayments, uint256 earningsSubjectToFees) = tick.getWithdrawablePayments(
                position,
                paymentsDoneCount
            );
            earnings = earningsSubjectToFees;
            withdrawable += totalWithdrawablePayments;
        }

        if (withdrawable == 0) revert LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE();

        // position update
        if (
            tick.borrowedAmount == 0 ||
            poolPhase == LoanTypes.PoolPhase.REPAID ||
            poolPhase == LoanTypes.PoolPhase.CANCELLED
        ) {
            _burn(positionId);
            delete positions[positionId];
        }

        // fees calculation and tranfers
        uint256 fees = earnings.mul(FEES_CONTROLLER.getInterestFeesRate());
        CUSTODIAN.withdraw(withdrawable - fees, msg.sender);

        emit Withdrawn(positionId, msg.sender, withdrawable - fees);
    }

    /**
     * @inheritdoc ILoanLender
     */
    function withdraw(
        uint256 positionId,
        uint256 amount
    ) external onlyLender onlyInPhase(LoanTypes.PoolPhase.BOOK_BUILDING) {
        LoanTypes.Position storage position = positions[positionId];

        // Validation
        if (ownerOf(positionId) != msg.sender) revert LoanErrors.LOAN_MGMT_ONLY_OWNER();
        if (position.depositBlockNumber == block.number) revert LoanErrors.LOAN_TIMELOCK();
        if (amount > position.depositedAmount) revert LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LARGE();
        if (amount < minDepositAmount) revert LoanErrors.LOAN_WITHDRAW_AMOUNT_TOO_LOW();
        if (position.depositedAmount - amount < minDepositAmount) revert LoanErrors.LOAN_REMAINING_AMOUNT_TOO_LOW();

        // Position udpate
        ticks[position.rate].depositedAmount -= amount;
        position.depositedAmount -= amount;
        deposits -= amount;

        // Transfer and event
        CUSTODIAN.withdraw(amount, msg.sender);
        emit PartiallyWithdrawn(positionId, msg.sender, amount);
    }

    /*//////////////////////////////////////////////////////////////
                           INTERNAL METHODS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Validation of the rate for the deposit and update rate actions
     * @param newRate Rate to be validated
     */
    function validateRate(uint256 newRate) internal view {
        if (newRate < MIN_RATE) revert LoanErrors.LOAN_OUT_OF_BOUND_MIN_RATE();
        if (newRate > MAX_RATE) revert LoanErrors.LOAN_OUT_OF_BOUND_MAX_RATE();
        if ((newRate - MIN_RATE) % RATE_SPACING != 0) revert LoanErrors.LOAN_INVALID_RATE_SPACING();
    }

    /**
     * @notice Validation of the withdraw logic
     * @param positionId ID of the position to validate the withdrawal for
     */
    function validateWithdraw(uint256 positionId) internal view {
        if (ownerOf(positionId) != msg.sender) revert LoanErrors.LOAN_MGMT_ONLY_OWNER();
        if (positions[positionId].depositBlockNumber == block.number) revert LoanErrors.LOAN_TIMELOCK();
        if (poolPhase == LoanTypes.PoolPhase.ORIGINATION || poolPhase == LoanTypes.PoolPhase.NON_STANDARD)
            revert LoanErrors.LOAN_WITHDRAWAL_NOT_AVAILABLE();
    }

    /*//////////////////////////////////////////////////////////////
                          TRANSFER OVERRIDES
    //////////////////////////////////////////////////////////////*/

    /**
     * @dev See {IERC721-transferFrom}.
     * Bear in mind that `safeTransferFrom` methods are internally using `transferFrom`, hence restrictions are also applied on these methods
     */
    function transferFrom(address from, address to, uint256 tokenId) public override {
        if (!rolesManager.isOperator(msg.sender)) revert LoanErrors.LOAN_ONLY_OPERATOR();

        super.transferFrom(from, to, tokenId);
    }
}
