// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import {IERC20} from 'openzeppelin-contracts/contracts/token/ERC20/IERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import '../common/custodian/IPoolCustodian.sol';
import '../common/fees/interfaces/IFeesController.sol';

/**
 * @title FundsTransfer library
 * @author Atlendis Labs
 * @dev Contains the utilities methods associated to transfers of funds between pool contract, pool custodian and fees controller contracts
 */
library FundsTransfer {
    using SafeERC20 for IERC20;

    /**
     * @dev Withdraw funds from the custodian, apply a fee and transfer the computed amount to a recipient address
     * @param token Address of the ERC20 token of the pool
     * @param custodian Pool custodian contract
     * @param recipient Recipient address
     * @param amount Amount of tokens to send to the sender
     * @param fees Amount of tokens to keep as fees
     */
    function chargedWithdraw(
        address token,
        IPoolCustodian custodian,
        address recipient,
        uint256 amount,
        uint256 fees
    ) external {
        custodian.withdraw(amount + fees, address(this));
        IERC20(token).safeTransfer(recipient, amount);
    }

    /**
     * @param token Address of the ERC20 token of the pool
     * @param spender Address that is allowed to spend
     * @param amount Amount that is allowed to spend by spender
     */
    function approve(address token, address spender, uint256 amount) external {
        IERC20(token).safeApprove(spender, amount);
    }

    /**
     * @dev Deposit funds to the custodian from the sender, apply a fee
     * @param token Address of the ERC20 token of the pool
     * @param custodian Pool custodian contract
     * @param amount Amount of tokens to send to the custodian
     * @param fees Amount of tokens to keep as fees
     */
    function chargedDepositToCustodian(address token, IPoolCustodian custodian, uint256 amount, uint256 fees) external {
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount + fees);
        custodian.deposit(amount, address(this));
    }

    /**
     * @dev Deposit funds to the custodian from the sender and withdraw fee amount from custodian to rcl
     * @param token Address of the ERC20 token of the pool
     * @param custodian Pool custodian contract
     * @param amount Amount of tokens to send to from the sender to the custodian
     * @param fees Amount of tokens to be sent from custodian to the rcl
     */
    function chargedRolloverDepositToCustodian(
        address token,
        IPoolCustodian custodian,
        uint256 amount,
        uint256 fees
    ) external {
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        if (amount > fees) {
            custodian.deposit(amount - fees, address(this));
        } else if (amount < fees) {
            custodian.withdraw(fees - amount, address(this));
        }
    }

    /**
     * @dev Approve fees to be pulled by the fees controller
     * @param token Address of the ERC20 token of the pool
     * @param feesController Fees controller contract
     * @param fees Amount of tokens to allow the fees controller to pull
     */
    function approveFees(address token, IFeesController feesController, uint256 fees) external {
        IERC20(token).safeIncreaseAllowance(address(feesController), fees);
    }
}
