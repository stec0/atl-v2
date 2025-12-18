// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import '../../../common/rewards/RewardsManager.sol';
import './interfaces/ILoanRewardsManager.sol';
import './interfaces/ILoan.sol';
import './interfaces/ILoanState.sol';

/**
 * @title LoanRewardsManager Manager
 * @author Atlendis Labs
 * @notice Implementation of the ILoanRewardsManager
 */
contract LoanRewardsManager is RewardsManager, ILoanRewardsManager {
    /**
     * @dev Modifier to ensure that the book building phase is not over
     */
    modifier onlyDuringBookBuildingPhase() {
        uint256 endTimestamp = ILoanState(address(POSITION_MANAGER)).getBookBuildingPhaseEndTimestamp();
        if (block.timestamp > endTimestamp) revert BOOK_BUILDING_PHASE_OVER();
        _;
    }

    /**
     * @dev Constructor
     * @param positionManager Address of the Loan contract for which the rewards program is started
     * @param _minPositionValue Minimum position required value in token decimals
     * @param name ERC721 name of the staked position NFT
     * @param symbol ERC721 symbol of the staked position NFT
     */
    constructor(
        address positionManager,
        uint256 _minPositionValue,
        string memory name,
        string memory symbol
    )
        RewardsManager(
            positionManager,
            _minPositionValue,
            IPool(positionManager).getLoanDuration(),
            IPool(positionManager).getLoanDuration() + ILoanState(positionManager).BOOK_BUILDING_PERIOD_DURATION(),
            name,
            symbol
        )
    {}

    /**
     * @inheritdoc ILoanRewardsManager
     */
    function stake(uint256 positionId) public onlyEnabled onlyLender onlyDuringBookBuildingPhase {
        uint256 lockingDuration = _deriveLockingDuration();
        _stake(positionId, lockingDuration);
    }

    /**
     * @inheritdoc ILoanRewardsManager
     */
    function batchStake(uint256[] calldata positionIds) public onlyEnabled onlyLender onlyDuringBookBuildingPhase {
        uint256 lockingDuration = _deriveLockingDuration();
        for (uint256 i; i < positionIds.length; ++i) {
            _stake(positionIds[i], lockingDuration);
        }
    }

    /**
     * @inheritdoc ILoanRewardsManager
     */
    function updateStake(uint256 positionId) public onlyEnabled onlyLender onlyDuringBookBuildingPhase {
        uint256 lockingDuration = _deriveLockingDuration();
        _updateStake(positionId, lockingDuration);
    }

    /**
     * @inheritdoc ILoanRewardsManager
     */
    function batchUpdateStake(
        uint256[] calldata positionIds
    ) public onlyEnabled onlyLender onlyDuringBookBuildingPhase {
        uint256 lockingDuration = _deriveLockingDuration();
        for (uint256 i; i < positionIds.length; ++i) {
            _updateStake(positionIds[i], lockingDuration);
        }
    }

    /**
     * @dev Retrieve informations of a position from the Loan contract
     * @param positionId ID of the position
     * @return owner Owner of the position
     * @return rate Rate of the position
     * @return depositedAmount Deposited amount of the position
     * @return status Status of the position, see {PositionStatus}
     */
    function _getPosition(
        uint256 positionId
    ) internal view override returns (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) {
        (owner, rate, depositedAmount, status) = ILoan(address(POSITION_MANAGER)).getPosition(positionId);
    }

    /**
     * @dev Derive the locking duration as the remaining time in the book building phase plus the loan duration
     * @return lockingDuration Locking duration in seconds
     */
    function _deriveLockingDuration() private view returns (uint256) {
        uint256 endTimestamp = ILoanState(address(POSITION_MANAGER)).getBookBuildingPhaseEndTimestamp();
        uint256 remainingTimeInBookBuildingPhase = endTimestamp - block.timestamp;
        uint256 lockingDuration = remainingTimeInBookBuildingPhase + POSITION_MANAGER.getLoanDuration();
        return lockingDuration;
    }
}
