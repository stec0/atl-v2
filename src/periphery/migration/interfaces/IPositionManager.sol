// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.0;
import './IPoolsController.sol';
import 'openzeppelin-contracts/contracts/token/ERC721/IERC721.sol';

/**
 * @title IPositionManager
 * @notice Interface for V1 pools NFTs
 **/
interface IPositionManager is IERC721 {
    /**
     * @notice Emitted when #withdraw is called and is a success
     * @return poolsController Borrow period the deposit was made in
     **/
    function pools() external view returns (IPoolsController poolsController);

    /**
     * @notice Emitted when #withdraw is called and is a success
     * @param tokenId The tokenId of the position
     * @return poolHash The identifier of the pool
     * @return adjustedBalance Adjusted balance of the position original deposit
     * @return rate Position bidding rate
     * @return underlyingToken Address of the tokens the position contains
     * @return remainingBonds Quantity of bonds remaining in the position after a partial withdraw
     * @return bondsMaturity Maturity of the position's remaining bonds
     * @return bondsIssuanceIndex Borrow period the deposit was made in
     **/
    function position(
        uint128 tokenId
    )
        external
        view
        returns (
            bytes32 poolHash,
            uint128 adjustedBalance,
            uint128 rate,
            address underlyingToken,
            uint128 remainingBonds,
            uint128 bondsMaturity,
            uint128 bondsIssuanceIndex
        );

    /**
     * @notice Returns the balance on custodian and the quantity of bond held
     * @param tokenId The tokenId of the position
     * @return bondsQuantity Quantity of bond held, represents funds borrowed
     * @return normalizedDepositedAmount Amount of deposit placed on custodian
     **/
    function getPositionRepartition(
        uint128 tokenId
    ) external view returns (uint128 bondsQuantity, uint128 normalizedDepositedAmount);

    /**
     * @notice Deposits tokens into the custodian and places a bid at the indicated rate within the
     * respective borrower's order book. A new position is created within the positions map that keeps
     * track of this position's composition. An ERC721 NFT is minted for the user as a representation
     * of the position.
     * @param to The address for which the position is created
     * @param amount The amount of tokens to be deposited
     * @param rate The rate at which to bid for a bonds
     * @param poolHash The identifier of the pool
     * @param underlyingToken The contract address of the token to be deposited
     **/
    function deposit(
        address to,
        uint128 amount,
        uint128 rate,
        bytes32 poolHash,
        address underlyingToken
    ) external returns (uint128 tokenId);

    /**
     * @notice Withdraws the amount of tokens that are deposited on the custodian.
     * The bonds portion of the position is not affected.
     * @param tokenId The tokenId of the position
     **/
    function withdraw(uint128 tokenId) external;
}
