// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../libraries/FixedPointMathLib.sol';
import '../libraries/BorrowerLogic.sol';
import './interfaces/IRCLBorrowers.sol';
import './RCLState.sol';

/**
 * @title RCLBorrowers
 * @author Atlendis Labs
 * @notice Implementation of IBorrowers
 */
abstract contract RCLBorrowers is IRCLBorrowers, RCLState {
    /*//////////////////////////////////////////////////////////////
                                LIBRARIES
    //////////////////////////////////////////////////////////////*/

    using FixedPointMathLib for uint256;

    /*//////////////////////////////////////////////////////////////
                                MODIFIERS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Restrict the sender of the message to the borrowe, i.e. default admin
     */
    modifier onlyBorrower() {
        _onlyBorrower();
        _;
    }

    /**
     * @notice Internal only borrower modifier used for contracts size optimization
     */
    function _onlyBorrower() internal view {
        if (!rolesManager.isBorrower(msg.sender)) revert RevolvingCreditLineErrors.RCL_ONLY_BORROWER();
    }

    /**
     * @notice Restrict the sender of the message to the repayer
     */
    modifier onlyRepayer() {
        _onlyRepayer();
        _;
    }

    /**
     * @notice Internal only repayer modifier used for contracts size optimization
     */
    function _onlyRepayer() internal view {
        if (!rolesManager.isRepayer(msg.sender)) revert RevolvingCreditLineErrors.RCL_ONLY_REPAYER();
    }

    /*//////////////////////////////////////////////////////////////
                        EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @inheritdoc IRCLBorrowers
     */
    function borrow(address to, uint256 toBeBorrowed) public onlyBorrower onlyInPhase(DataTypes.PoolPhase.OPEN) {
        uint256 fees = _borrow(to, toBeBorrowed);
        FundsTransfer.chargedWithdraw({
            token: TOKEN,
            custodian: CUSTODIAN,
            recipient: to,
            amount: toBeBorrowed - fees,
            fees: fees
        });
    }

    /**
     * @inheritdoc IRCLBorrowers
     */
    function repay() public onlyRepayer notInPhase(DataTypes.PoolPhase.NON_STANDARD) {
        (uint256 toBeRepaid, uint256 fees) = _repay();

        FundsTransfer.chargedDepositToCustodian({
            token: TOKEN,
            custodian: CUSTODIAN,
            amount: toBeRepaid - fees,
            fees: fees
        });
    }

    /**
     * @inheritdoc IRCLBorrowers
     */
    function rollover(address to, uint256 newBorrowAmount) external onlyBorrower onlyInPhase(DataTypes.PoolPhase.OPEN) {
        if (!rolloverActive) revert RevolvingCreditLineErrors.RCL_ROLLOVER_NOT_ACTIVE();
        if (currentLoan.maturity > 0 && block.timestamp > currentLoan.maturity)
            revert RevolvingCreditLineErrors.RCL_LATE_ROLLOVER();

        (uint256 totalInflow, uint256 repayFees) = _repay();

        bool enforceFlatNetting = newBorrowAmount == 0;
        if (enforceFlatNetting) newBorrowAmount = totalInflow.divUp(ONE - FEES_CONTROLLER.getBorrowingFeesRate());

        uint256 borrowFees = _borrow(to, newBorrowAmount);
        uint256 totalOutFlow = newBorrowAmount - borrowFees;
        uint256 totalFees = borrowFees + repayFees;

        if (totalOutFlow == totalInflow || enforceFlatNetting)
            if (totalFees != 0) CUSTODIAN.withdraw(totalFees, address(this));
        if (totalOutFlow < totalInflow)
            FundsTransfer.chargedRolloverDepositToCustodian({
                token: TOKEN,
                custodian: CUSTODIAN,
                amount: totalInflow - totalOutFlow,
                fees: totalFees
            });
        if (totalOutFlow > totalInflow) {
            FundsTransfer.chargedWithdraw({
                token: TOKEN,
                custodian: CUSTODIAN,
                recipient: to,
                amount: totalOutFlow - totalInflow,
                fees: totalFees
            });
        }
    }

    /*//////////////////////////////////////////////////////////////
                        INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Executes the borrow with all relevant state changes
     * @param to Address to which borrowed amount is being sent
     * @param toBeBorrowed The amount being borrowed
     * @return fees The fees charged during the borrow
     */
    function _borrow(address to, uint256 toBeBorrowed) private returns (uint256 fees) {
        validateBorrow(toBeBorrowed, to);

        if (currentLoan.maturity == 0) {
            currentLoan.maturity = block.timestamp + LOAN_DURATION;
            currentLoan.lateRepayFeeRate = LATE_REPAYMENT_FEE_RATE;
            currentLoan.id++;
        }

        uint256 toBeRepaid = BorrowerLogic.borrow(ticks, currentLoan, toBeBorrowed, MIN_RATE, MAX_RATE, RATE_SPACING);

        amendGlobalAmountsOnBorrow(toBeBorrowed, toBeRepaid);

        fees = FEES_CONTROLLER.registerBorrowingFees(toBeBorrowed);
        emit Borrowed(toBeBorrowed - fees, fees, to);
    }

    /**
     * @notice Executes the repay with all relevant state changes
     * @return toBeRepaid The amount that was repaid by the borrower
     * @return fees The fees charged during the repay
     */
    function _repay() private returns (uint256 toBeRepaid, uint256 fees) {
        validateRepay();
        uint256 lateRepayFees;
        uint256 earlyRepaymentReduction;
        (fees, lateRepayFees, earlyRepaymentReduction) = BorrowerLogic.repay(
            ticks,
            currentLoan,
            LATE_REPAYMENT_FEE_RATE,
            MIN_RATE,
            MAX_RATE,
            RATE_SPACING,
            FEES_CONTROLLER,
            REPAYMENT_PERIOD
        );

        toBeRepaid = totalToBeRepaid + lateRepayFees - earlyRepaymentReduction;

        amendGlobalsOnRepay();
        emit Repaid(toBeRepaid - fees, fees);
    }

    function validateBorrow(uint256 amount, address to) internal view {
        if (currentLoan.maturity > 0 && block.timestamp > currentLoan.maturity)
            revert RevolvingCreditLineErrors.RCL_MATURITY_PASSED();
        if (amount + totalBorrowed > maxBorrowableAmount) revert RevolvingCreditLineErrors.RCL_AMOUNT_EXCEEDS_MAX();
        if (amount < minDepositAmount) revert RevolvingCreditLineErrors.RCL_BORROW_AMOUNT_TOO_LOW();
        if (!rolesManager.isRepayer(to)) revert RevolvingCreditLineErrors.RCL_ONLY_REPAYER();
    }

    function validateRepay() internal view {
        if (currentLoan.maturity == 0) revert RevolvingCreditLineErrors.RCL_NO_LOAN_RUNNING();
        if (currentLoan.maturity - LOAN_DURATION == block.timestamp) revert RevolvingCreditLineErrors.RCL_TIMELOCK();
        if (block.timestamp < currentLoan.maturity - REPAYMENT_PERIOD && !earlyRepayActive)
            revert RevolvingCreditLineErrors.RCL_REPAY_TOO_EARLY();
    }

    /**
     * @notice Update global pool variables during a repayment
     */
    function amendGlobalsOnRepay() internal {
        loans[currentLoan.id] = currentLoan;
        if (block.timestamp > currentLoan.maturity) {
            loans[currentLoan.id].lateRepayTimeDelta = block.timestamp - currentLoan.maturity;
        } else if (block.timestamp < currentLoan.maturity - REPAYMENT_PERIOD) {
            loans[currentLoan.id].earlyRepayTimeDelta = currentLoan.maturity - block.timestamp;
        }
        loans[currentLoan.id].interestFeesRate = FEES_CONTROLLER.getInterestFeesRate();
        currentLoan.maturity = 0;
        totalBorrowed = 0;
        totalToBeRepaid = 0;
    }

    /**
     * @notice Update global amount pool variables during a borrow
     * @param borrowed Borrowed amount
     * @param toBeRepaid Amount to be repaid
     */
    function amendGlobalAmountsOnBorrow(uint256 borrowed, uint256 toBeRepaid) internal {
        totalToBeRepaid += toBeRepaid;
        totalBorrowed += borrowed;
    }
}
