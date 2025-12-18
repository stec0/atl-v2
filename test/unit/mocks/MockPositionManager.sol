// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'openzeppelin-contracts/contracts/token/ERC721/ERC721.sol';
import 'openzeppelin-contracts/contracts/token/ERC20/ERC20.sol';
import '../../../src/common/rewards/PositionStatus.sol';
import '../../../src/common/roles-manager/interfaces/IRolesManager.sol';
import '../../../src/interfaces/IPool.sol';

contract MockPositionManager is IPool, ERC721 {
    mapping(uint256 => uint256) values;
    mapping(uint256 => uint256) rates;
    mapping(uint256 => PositionStatus) statuses;
    uint256 private maturity;

    address private immutable UNDERLYING_TOKEN;

    address public rolesManager;

    address public CUSTODIAN;
    uint256 public LOAN_DURATION;
    uint256 public ONE;

    uint256 public totalBorrowed;
    uint256 public totalToBeRepaid;
    uint256 public currentAccruals;

    constructor(address token, address _rolesManager) ERC721('mockPM', 'MPM') {
        UNDERLYING_TOKEN = token;
        ONE = 10 ** ERC20(token).decimals();
        LOAN_DURATION = 1 days;

        rolesManager = _rolesManager;
    }

    function mint(uint256 id, uint256 rate, uint256 value, address to) public {
        _mint(to, id);
        values[id] = value;
        rates[id] = rate;
        statuses[id] = PositionStatus.AVAILABLE;
    }

    function burn(uint256 id) public {
        _burn(id);
        delete values[id];
        delete rates[id];
    }

    function update(uint256 id, uint256 rate, uint256 value) public {
        values[id] = value;
        rates[id] = rate;
    }

    function updateStatus(uint256 id, PositionStatus status) public {
        statuses[id] = status;
    }

    function updateMaturity(uint256 _maturity) public {
        maturity = _maturity;
    }

    function getPosition(uint256 positionId) public view returns (address, uint256, uint256, PositionStatus) {
        return (ownerOf(positionId), rates[positionId], values[positionId], statuses[positionId]);
    }

    struct PositionDetachedAmounts {
        uint256 borrowed;
        uint256 expectedAccruals;
    }

    struct PositionReconfiguredData {
        uint256 depositLoanId;
        uint256 reconfigured;
    }

    function positions(
        uint256 positionId
    )
        public
        view
        returns (
            uint256 baseDeposit,
            uint256 rate,
            uint256 epochId,
            uint256 creationTimestamp,
            uint256 optOutLoanId,
            uint256 detachLoanId,
            PositionDetachedAmounts memory detached,
            PositionReconfiguredData memory reconfigured
        )
    {
        return (
            values[positionId],
            rates[positionId],
            0,
            0,
            statuses[positionId] == PositionStatus.UNAVAILABLE ? 1 : 0,
            0,
            PositionDetachedAmounts(0, 0),
            PositionReconfiguredData(0, 0)
        );
    }

    function getPositionRepartition(
        uint256 positionId
    ) external view returns (uint256 unborrowedAmount, uint256 borrowedAmount) {
        if (statuses[positionId] == PositionStatus.BORROWED) {
            return (0, values[positionId]);
        }
        return (values[positionId], 0);
    }

    function getPositionCurrentValue(uint256 positionId) external view returns (uint256 positionCurrentValue) {}

    function updateRate(uint256 positionId, uint256 newRate) public {
        require(_exists(positionId));
        rates[positionId] = newRate;
    }

    function getLoanDuration() public view returns (uint256 loanDuration) {
        loanDuration = LOAN_DURATION;
    }

    function updateLoanDuration(uint256 loanDuration) public {
        LOAN_DURATION = loanDuration;
    }

    function getMaturity() public view returns (uint256) {
        return maturity;
    }

    function getRolesManager() public view returns (address) {
        return rolesManager;
    }

    function updateTotalBorrowed(uint256 _totalBorrowed) public {
        totalBorrowed = _totalBorrowed;
    }

    function updateTotalToBeRepaid(uint256 _totalToBeRepaid) public {
        totalToBeRepaid = _totalToBeRepaid;
    }

    function updateTotalCurrentAccruals(uint256 _currentAccruals) public {
        currentAccruals = _currentAccruals;
    }

    function getCurrentAccruals() external view returns (uint256) {
        return currentAccruals;
    }
}
