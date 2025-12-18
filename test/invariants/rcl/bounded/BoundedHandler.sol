// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../interfaces/IInvariantTest.sol';
import '../unbounded/UnboundedHandler.sol';

contract BoundedHandler is UnboundedHandler {
    uint256 immutable maxDepositAmount;
    IInvariantTest testContract;

    constructor(
        address rcl,
        address invariantContract,
        uint256 tokenPrecision,
        uint256 _minDepositAmount,
        uint256 _maxBorrowAbleAmount,
        address _governance,
        uint256 _loanDuration,
        uint256 _repaymentPeriod,
        FreeERC20 _token,
        bytes32 _poolId
    )
        UnboundedHandler(
            rcl,
            tokenPrecision,
            _minDepositAmount,
            _maxBorrowAbleAmount,
            _governance,
            _loanDuration,
            _repaymentPeriod,
            _token,
            _poolId
        )
    {
        maxDepositAmount = 100 * minDepositAmount;
        testContract = IInvariantTest(invariantContract);
    }

    modifier useTimestamps() {
        vm.warp(testContract.currentTimestamp());
        _;
        testContract.setCurrentTimestamp(block.timestamp);
    }

    /*//////////////////////////////////////////////////////////////
                            LENDER FUCTIONS
    //////////////////////////////////////////////////////////////*/

    function deposit(uint256 amount, uint256 ratesIndex) public override useTimestamps {
        amount = bound(amount, minDepositAmount, maxDepositAmount);
        super.deposit(amount, ratesIndex);
        numCalls['bounded.deposit']++;
    }

    function updateRate(
        uint256 ratesIndex,
        uint256 positionIndex
    ) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];
        (, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(positionId);
        if (borrowedAmount > 0) return;
        if (positionIdOptedOut[positionId] == true) return;

        super.updateRate(ratesIndex, positionIndex);
        numCalls['bounded.updateRate']++;
    }

    function fullWithdraw(uint256 positionIndex) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];
        (, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(positionId);
        if (borrowedAmount > 0) return;

        super.fullWithdraw(positionIndex);

        numCalls['bounded.fullWithdraw']++;
    }

    function partialWithdraw(
        uint256 positionIndex,
        uint256 amountToWithdraw
    ) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];
        (, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(positionId);
        if (borrowedAmount > 0) return;

        uint256 positionValue = revolvingCreditLineInstance.getPositionCurrentValue(positionId);
        if (positionValue < minDepositAmount || positionValue - minDepositAmount < minDepositAmount) return;
        amountToWithdraw = bound(amountToWithdraw, minDepositAmount, positionValue - minDepositAmount);

        super.partialWithdraw(positionIndex, amountToWithdraw);
        numCalls['bounded.partialWithdraw']++;
    }

    function detach(uint256 positionIndex) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        (uint256 unborrowedAmount, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(
            positionId
        );
        if (borrowedAmount == 0 || unborrowedAmount == 0) return;
        if (borrowedAmount < minDepositAmount || unborrowedAmount < minDepositAmount) return;

        super.detach(positionIndex);
        numCalls['bounded.detach']++;
    }

    function optOut(uint256 positionIndex) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];

        if (positionIdOptedOut[positionId]) return;
        (, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(positionId);
        if (borrowedAmount == 0) return;
        if (block.timestamp > revolvingCreditLineInstance.getMaturity()) return;

        super.optOut(positionIndex);
        numCalls['bounded.optOut']++;
    }

    function partialExit(
        uint256 positionIndex,
        uint256 borrowedAmountToExit,
        uint256 ratesIndex,
        uint256 timeDelta
    ) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        timeDelta = bound(timeDelta, 0, revolvingCreditLineInstance.getLoanDuration() / 10);
        uint256 positionId = existingPositions[positionIndex];
        (uint256 unborrowedAmount, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(
            positionId
        );

        if (positionIdOptedOut[positionId]) return;
        if (borrowedAmount == 0) return;
        if (unborrowedAmount > 0) return;
        if (borrowedAmount < minDepositAmount || borrowedAmount - minDepositAmount < minDepositAmount) return;
        if (block.timestamp + timeDelta > revolvingCreditLineInstance.getMaturity()) return;

        borrowedAmountToExit = bound(borrowedAmountToExit, minDepositAmount, borrowedAmount - minDepositAmount);
        uint256 positionValue = revolvingCreditLineInstance.getPositionCurrentValue(positionId);
        super.deposit(positionValue * 2, ratesIndex);

        skip(timeDelta);
        super.partialExit(positionIndex, borrowedAmountToExit, 0, 0);
        numCalls['bounded.partialExit']++;
    }

    function fullExit(
        uint256 positionIndex,
        uint256 ratesIndex,
        uint256 timeDelta
    ) public override _avoidRevertingCallNoPositionExists useTimestamps {
        positionIndex = bound(positionIndex, 0, existingPositions.length - 1);
        uint256 positionId = existingPositions[positionIndex];
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        timeDelta = bound(timeDelta, 0, revolvingCreditLineInstance.getLoanDuration() / 10);

        if (positionIdOptedOut[positionId]) return;
        (, uint256 borrowedAmount) = revolvingCreditLineInstance.getPositionRepartition(positionId);

        if (borrowedAmount == 0) return;
        if (block.timestamp + timeDelta > revolvingCreditLineInstance.getMaturity()) return;
        uint256 positionValue = revolvingCreditLineInstance.getPositionCurrentValue(positionId);
        super.deposit(positionValue * 2, ratesIndex);

        skip(timeDelta);
        super.fullExit(positionIndex, 0, 0);
        numCalls['bounded.fullExit']++;
    }

    /*//////////////////////////////////////////////////////////////
                            BORROWER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function borrow(uint256 toBeBorrowed) public override useTimestamps {
        uint256 currentMaturity = revolvingCreditLineInstance.getMaturity();
        if (currentMaturity > 0 && block.timestamp > currentMaturity) return;

        if (maxBorrowAbleAmount - revolvingCreditLineInstance.totalBorrowed() < minDepositAmount) return;

        toBeBorrowed = bound(
            toBeBorrowed,
            minDepositAmount,
            maxBorrowAbleAmount - revolvingCreditLineInstance.totalBorrowed()
        );

        for (uint256 i = 0; i <= 9; i++) {
            super.deposit(toBeBorrowed / 10 + ONE, i);
        }

        super.borrow(toBeBorrowed);
        numCalls['bounded.borrow']++;
    }

    function repay(uint256 _time) public override useTimestamps {
        uint256 currentMaturity = revolvingCreditLineInstance.getMaturity();
        if (currentMaturity == 0) return;
        if (block.timestamp < currentMaturity - rclRepaymentPeriod) super.repay(_time);
        numCalls['bounded.repay']++;
    }
}
