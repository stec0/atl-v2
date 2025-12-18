// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol';
import 'openzeppelin-contracts/contracts/utils/cryptography/MerkleProof.sol';

import '../../libraries/FixedPointMathLib.sol';
import '../roles-manager/interfaces/IRolesManager.sol';
import './BaseNonStandardRepaymentModule.sol';

/**
 * @title ManagedNonStandardRepaymentModule
 * @author Atlendis Labs
 * Contract handling the repayment cases not supported by the pool
 *
 * Extension of {BaseNonStandardRepaymentModule} implementing the {withdraw} function
 * Withdraw distributes compensation according to a merkle tree root set by governance
 * The tree leaf should be set as keccak256(abi.encode(positionId, compensationAmount)) and calculated offchain by governance
 */
contract ManagedNonStandardRepaymentModule is BaseNonStandardRepaymentModule {
    using FixedPointMathLib for uint256;
    using SafeERC20 for ERC20;

    constructor(
        string memory name,
        string memory symbol,
        address _pool
    ) BaseNonStandardRepaymentModule(name, symbol, _pool) {}

    /*//////////////////////////////////////////////////////////////
                          ROOT SETTING
    //////////////////////////////////////////////////////////////*/

    function setRoot(bytes32 _root) public override onlyGovernance {
        root = _root;
        emit RootSet(root);
    }

    /*//////////////////////////////////////////////////////////////
                          POSITION WITHDRAWING
    //////////////////////////////////////////////////////////////*/

    function withdraw(
        uint256 positionId,
        uint256 compensationAmount,
        bytes32[] calldata proof
    ) public override _onlyActive {
        if (!rolesManager.isLender(msg.sender)) revert NSR_ONLY_LENDER();

        (uint256 withdrawable, ) = POOL.getPositionRepartition(positionId);
        uint256 totalWithdrawnAmount = withdrawable;
        if (repaidAmount != 0) {
            if (root == 0) revert NSR_ROOT_NOT_SET();
            bytes32 leaf = keccak256(abi.encode(positionId, compensationAmount));
            if (!MerkleProof.verify(proof, root, leaf)) revert NSR_PROOF_VERIFICATION_FAIL();
            totalWithdrawnAmount += compensationAmount;
        }

        // if the withdrawn amount is less than the position current value, mint a debt token
        uint256 positionCurrentValue = POOL.getPositionCurrentValue(positionId);
        if (positionCurrentValue > totalWithdrawnAmount) {
            debts[positionId] = positionCurrentValue - totalWithdrawnAmount;
            _safeMint(msg.sender, positionId);
        }

        // exchange pool positions for token compensation
        POOL.transferFrom(msg.sender, address(this), positionId);
        TOKEN.safeTransfer(msg.sender, totalWithdrawnAmount);

        emit Withdrawn(positionId, positionCurrentValue, totalWithdrawnAmount);
    }
}
