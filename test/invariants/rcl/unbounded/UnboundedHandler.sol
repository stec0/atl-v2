// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'test/utils/Setup.sol';
import 'test/unit/mocks/FreeERC20.sol';

/// @dev The unbounded handler only reduces reverts by:
/// - basic time transistions
/// - bounds rates due to their discrete nature
/// - keeps track of positions
/// - manages access control

contract UnboundedHandler is Test {
    RevolvingCreditLine internal revolvingCreditLineInstance;
    uint256 internal ONE;
    address internal constant lender = address(uint160(uint256(keccak256('LENDER_ONE'))));
    address internal constant borrower = address(uint160(uint256(keccak256('BORROWER'))));
    uint256 internal minDepositAmount;
    uint256 internal maxBorrowAbleAmount;
    address internal governance;
    bytes32 internal BORROWER_ROLE;
    CentralRolesManager internal rolesManager;
    bool public isExpectedRevert;
    uint256 public totalExpectedReverts;
    uint256 rclLoanDuration;
    uint256 rclRepaymentPeriod;
    address custodian;

    uint256[10] internal rates;
    mapping(uint256 => uint256) internal positionIdToArrayIndex;
    mapping(uint256 => bool) internal positionIdOptedOut;
    mapping(bytes32 => uint256) public numCalls;
    uint256 internal totalNumberOfMintedPositions;
    uint256[] internal existingPositions;

    bytes32 poolId;

    uint256 constant averageBlockTime = 12;

    FreeERC20 token;

    constructor(
        address rcl,
        uint256 tokenPrecision,
        uint256 _minDepositAmount,
        uint256 _maxBorrowAbleAmount,
        address _governance,
        uint256 _loanDuration,
        uint256 _repaymentPeriod,
        FreeERC20 _token,
        bytes32 _poolId
    ) {
        poolId = _poolId;
        revolvingCreditLineInstance = RevolvingCreditLine(rcl);
        ONE = 10 ** tokenPrecision;
        minDepositAmount = _minDepositAmount;
        maxBorrowAbleAmount = _maxBorrowAbleAmount;
        governance = _governance;
        rolesManager = CentralRolesManager(address(revolvingCreditLineInstance.getRolesManager()));
        BORROWER_ROLE = rolesManager.BORROWER_ROLE();
        isExpectedRevert = true;
        rclLoanDuration = _loanDuration;
        rclRepaymentPeriod = _repaymentPeriod;
        custodian = address(revolvingCreditLineInstance.CUSTODIAN());

        for (uint256 i = 1; i < 11; i++) {
            rates[i - 1] = (ONE / 100) * (i + 5);
        }

        token = _token;

        vm.label(borrower, 'Borrower');
        vm.label(lender, 'Lender');
        vm.label(address(this), 'Handler');
    }

    /*//////////////////////////////////////////////////////////////
                            LENDER FUCTIONS
    //////////////////////////////////////////////////////////////*/

    function deposit(uint256 amount, uint256 ratesIndex) public virtual {
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        token.mint(lender, amount);
        vm.prank(lender, lender);
        token.approve(custodian, amount);
        vm.prank(lender, lender);
        try revolvingCreditLineInstance.deposit(rates[ratesIndex], amount, lender) {
            numCalls['unbounded.deposit']++;
            positionIdToArrayIndex[totalNumberOfMintedPositions] = existingPositions.length;
            existingPositions.push(totalNumberOfMintedPositions);
            totalNumberOfMintedPositions++;
        } catch (bytes memory err) {
            revert(string(err));
        }
    }

    function updateRate(
        uint256 ratesIndex,
        uint256 positionIndex
    ) public virtual _skipTimeToAvoidTimeLock _avoidRevertingCallNoPositionExists {
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);

        uint256 positionId = existingPositions[positionIndex];
        (, uint256 rate, , , , , , ) = revolvingCreditLineInstance.positions(positionId);
        uint256 updatedRate;
        if (rates[ratesIndex] != rate) {
            updatedRate = rates[ratesIndex];
        } else {
            if (ratesIndex == 0) {
                updatedRate = rates[9];
            } else {
                updatedRate = rates[ratesIndex - 1];
            }
        }
        vm.prank(lender, lender);
        revolvingCreditLineInstance.updateRate(positionId, updatedRate);
        numCalls['unbounded.updateRate']++;
    }

    function fullWithdraw(
        uint256 positionIndex
    ) public virtual _skipTimeToAvoidTimeLock _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        vm.prank(lender, lender);
        try revolvingCreditLineInstance.withdraw(positionId, type(uint256).max) {
            numCalls['unbounded.fullWithdraw']++;
            _removePositionId(positionId);
        } catch (bytes memory err) {
            revert(string(err));
        }
    }

    function partialWithdraw(
        uint256 positionIndex,
        uint256 amountToWithdraw
    ) public virtual _skipTimeToAvoidTimeLock _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        vm.prank(lender, lender);
        try revolvingCreditLineInstance.withdraw(positionId, amountToWithdraw) {
            numCalls['unbounded.partialWithdraw']++;
            if (positionIdOptedOut[positionId] = true) {
                _removePositionId(positionId);
            }
        } catch (bytes memory err) {
            revert(string(err));
        }
    }

    function detach(uint256 positionIndex) public virtual _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        vm.prank(lender, lender);
        revolvingCreditLineInstance.detach(positionId);
        numCalls['unbounded.detach']++;
    }

    function optOut(uint256 positionIndex) public virtual _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        vm.prank(lender, lender);
        try revolvingCreditLineInstance.optOut(positionId) {
            numCalls['unbounded.optOut']++;
            positionIdOptedOut[positionId] = true;
        } catch (bytes memory err) {
            revert(string(err));
        }
    }

    function partialExit(
        uint256 positionIndex,
        uint256 borrowedAmountToExit,
        uint256,
        uint256
    ) public virtual _skipTimeToAvoidExitImprecisions _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];
        vm.prank(lender, lender);
        revolvingCreditLineInstance.exit(positionId, borrowedAmountToExit);
        numCalls['unbounded.partialExit']++;
    }

    function fullExit(
        uint256 positionIndex,
        uint256,
        uint256
    ) public virtual _skipTimeToAvoidExitImprecisions _avoidRevertingCallNoPositionExists {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        vm.prank(lender, lender);
        try revolvingCreditLineInstance.exit(positionId, type(uint256).max) {
            _removePositionId(positionId);
            numCalls['unbounded.fullExit']++;
        } catch (bytes memory err) {
            revert(string(err));
        }
    }

    /*//////////////////////////////////////////////////////////////
                            BORROWER FUCTIONS
    //////////////////////////////////////////////////////////////*/

    function borrow(uint256 toBeBorrowed) public virtual {
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, poolId));
        rolesManager.grantRole(role, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, toBeBorrowed);
        numCalls['unbounded.borrow']++;
    }

    function repay(uint256 _time) public virtual _skipTimeToValidRepaymentPeriod(_time) {
        vm.prank(governance, governance);
        bytes32 role = keccak256(abi.encodePacked(BORROWER_ROLE, poolId));
        rolesManager.grantRole(role, borrower);

        token.mint(borrower, type(uint256).max / 100);
        vm.startPrank(borrower, borrower);
        token.approve(address(revolvingCreditLineInstance), type(uint256).max);
        revolvingCreditLineInstance.repay();
        vm.stopPrank();
        numCalls['unbounded.repay']++;
    }

    /*//////////////////////////////////////////////////////////////
                            INTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function _removePositionId(uint256 positionId) internal {
        uint256 index = positionIdToArrayIndex[positionId];
        require(index < existingPositions.length, 'Invalid index');

        // Swap the element to remove with the last element in the array
        existingPositions[index] = existingPositions[existingPositions.length - 1];
        positionIdToArrayIndex[existingPositions[index]] = index;
        existingPositions.pop();
    }

    /*//////////////////////////////////////////////////////////////
                            MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier _skipTimeToValidRepaymentPeriod(uint256 _time) {
        uint256 maturity = revolvingCreditLineInstance.getMaturity();
        if (block.timestamp < maturity) {
            _time = bound(_time, maturity - rclRepaymentPeriod, maturity);
            vm.warp(_time);
        }
        _;
    }

    modifier _skipTimeToAvoidTimeLock() {
        skip(1);
        _;
    }

    modifier _avoidRevertingCallNoPositionExists() {
        if (existingPositions.length == 0) return;
        _;
    }

    /// @dev Due to rounding and differing arithmetic operations this modifier avoids an exit within same block then a borrow
    // which would cause an underflow in exit function
    modifier _skipTimeToAvoidExitImprecisions() {
        skip(averageBlockTime);
        _;
    }
}
