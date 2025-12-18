// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../common/rewards/RewardsManager.sol';
import './interfaces/IRCLRewardsManager.sol';
import './RevolvingCreditLine.sol';

/**
 * @title RCLRewardsManager
 * @author Atlendis Labs
 * @notice Implementation of the IRCLRewardsManager
 */
contract RCLRewardsManager is RewardsManager, IRCLRewardsManager {
    /**
     * @dev Storage used when performing an opt out of the underlying staked position
     *      See {optOut} for more details
     */
    uint256 public deltaOptOutLockingDuration;

    /**
     * @dev Constructor
     * @param positionManager Address of the Revolving Credit Lines contract for which the rewards program is started
     * @param _minPositionValue Minimum position required value in order to stake, in token decimals
     * @param _minLockingDuration Minimum locking duration allowed for term rewards, in seconds
     * @param _maxLockingDuration Maximum locking duration allowed for term rewards, in seconds
     * @param _deltaOptOutLockingDuration Allowed opt out delta duration, in seconds
     * @param name ERC721 name of the staked position NFT
     * @param symbol ERC721 symbol of the staked position NFT
     */
    constructor(
        address positionManager,
        uint256 _minPositionValue,
        uint256 _minLockingDuration,
        uint256 _maxLockingDuration,
        uint256 _deltaOptOutLockingDuration,
        string memory name,
        string memory symbol
    ) RewardsManager(positionManager, _minPositionValue, _minLockingDuration, _maxLockingDuration, name, symbol) {
        deltaOptOutLockingDuration = _deltaOptOutLockingDuration;
    }

    /**
     * @inheritdoc IRCLRewardsManager
     */
    function stake(uint256 positionId, uint256 lockingDuration) public onlyEnabled onlyLender {
        _stake(positionId, lockingDuration);
    }

    /**
     * @inheritdoc IRCLRewardsManager
     */
    function batchStake(uint256[] calldata positionIds, uint256 lockingDuration) public onlyEnabled onlyLender {
        for (uint256 i; i < positionIds.length; ++i) {
            _stake(positionIds[i], lockingDuration);
        }
    }

    /**
     * @inheritdoc IRCLRewardsManager
     */
    function updateStake(uint256 positionId, uint256 lockingDuration) public onlyEnabled onlyLender {
        _updateStake(positionId, lockingDuration);
    }

    /**
     * @inheritdoc IRCLRewardsManager
     */
    function batchUpdateStake(uint256[] calldata positionIds, uint256 lockingDuration) public onlyEnabled onlyLender {
        for (uint256 i; i < positionIds.length; ++i) {
            _updateStake(positionIds[i], lockingDuration);
        }
    }

    /**
     * @inheritdoc IRCLRewardsManager
     * @dev An opt out is forbidden if the position has a term reward with a term greater than the maturity plus the allowed delta
     */
    function optOut(uint256 positionId) public onlyLender {
        address owner = ownerOf(positionId);
        if (msg.sender != owner) revert UNAUTHORIZED(msg.sender, owner);

        (, , , PositionStatus status) = _getPosition(positionId);
        if (status != PositionStatus.BORROWED) revert POSITION_NOT_BORROWED(status);

        uint256 maturity = POSITION_MANAGER.getMaturity();

        uint256 maximumRequiredTerm = maturity + deltaOptOutLockingDuration;
        for (uint256 i; i < termRewardsModules.length; ++i) {
            uint256 term = ITermRewardsModule(termRewardsModules[i]).getTerm(positionId);
            if (term > maximumRequiredTerm) revert TOO_LONG_TERM_PENDING(term, maximumRequiredTerm);
        }

        for (uint256 i; i < continuousRewardsModules.length; ++i) {
            IContinuousRewardsModule(continuousRewardsModules[i]).unstake(positionId, owner);
        }

        IRevolvingCreditLine revolvingCreditLine = IRevolvingCreditLine(address(POSITION_MANAGER));
        revolvingCreditLine.optOut(positionId);
    }

    /**
     * @inheritdoc IRCLRewardsManager
     */
    function updateDeltaOptOutLockingDuration(uint256 _deltaOptOutLockingDuration) public onlyGovernance {
        deltaOptOutLockingDuration = _deltaOptOutLockingDuration;

        emit DeltaOptOutLockingDurationUpdated(deltaOptOutLockingDuration);
    }

    /**
     * @dev Retrieve informations of a position from the Revolving Credit Lines contract
     * @param positionId ID of the position
     * @return owner Owner of the position
     * @return rate Rate of the position
     * @return depositedAmount Deposited amount of the position as the sum of the unborrowed and borrowed parts, in token decimals
     * @return status Status of the position, see {PositionStatus}
     */
    function _getPosition(
        uint256 positionId
    ) internal view override returns (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) {
        owner = RevolvingCreditLine(address(POSITION_MANAGER)).ownerOf(positionId);
        (, uint256 _rate, , , uint256 optOutLoanId, , , ) = RevolvingCreditLine(address(POSITION_MANAGER)).positions(
            positionId
        );
        (uint256 unborrowedAmount, uint256 borrowedAmount) = POSITION_MANAGER.getPositionRepartition(positionId);

        rate = _rate;
        if (optOutLoanId > 0) return (owner, rate, unborrowedAmount + borrowedAmount, PositionStatus.UNAVAILABLE);

        if (borrowedAmount == 0) {
            return (owner, rate, unborrowedAmount, PositionStatus.AVAILABLE);
        }

        return (owner, rate, unborrowedAmount + borrowedAmount, PositionStatus.BORROWED);
    }
}
