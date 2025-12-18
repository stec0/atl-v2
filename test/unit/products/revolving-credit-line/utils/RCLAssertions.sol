// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'forge-std/Test.sol';

import 'src/products/RevolvingCreditLines/libraries/DataTypes.sol';
import 'src/products/RevolvingCreditLines/RevolvingCreditLine.sol';
import 'src/common/fees/CentralFeesController.sol';
import 'src/common/rewards/PositionStatus.sol';

abstract contract RCLAssertions is Test {
    address rclAddress;
    uint8 decimals;

    /// @dev replicate tick struct without nested mappings to pass via memory
    struct SimplifiedTick {
        uint256 yieldFactor;
        uint256 loanStartEpochId;
        uint256 currentEpochId;
        uint256 latestLoanId;
        uint256 optedOutPositionsCount;
        DataTypes.BaseEpochsAmounts baseEpochsAmounts;
        DataTypes.NewEpochsAmounts newEpochsAmounts;
        DataTypes.TickDetachedAmounts detachedAmounts;
        DataTypes.OptedOutDetachedAmounts optedOutDetachedAmounts;
    }

    function setRclAddress(address rclAddr) internal {
        rclAddress = rclAddr;
    }

    function setTokenDecimals(uint8 _decimals) internal {
        decimals = _decimals;
    }

    ///////////////////////////
    ///// Data structures /////
    ///////////////////////////

    function assertPositionState(
        DataTypes.Position memory expectedPosition,
        uint256 positionId,
        address expectedOwner
    ) internal {
        {
            (
                uint256 baseDeposit,
                uint256 rate,
                uint256 epochId,
                uint256 creationTimestamp,
                uint256 optOutLoanId,
                uint256 detachLoanId,
                DataTypes.PositionDetachedAmounts memory detachedAmounts,
                DataTypes.PositionReconfiguredData memory reconfigured
            ) = RevolvingCreditLine(rclAddress).positions(positionId);

            address owner;
            try RevolvingCreditLine(rclAddress).ownerOf(positionId) returns (address _owner) {
                owner = _owner;
            } catch {}
            assertEq(expectedOwner, owner, 'owner error');

            assertApproxEqAbs(
                baseDeposit,
                expectedPosition.baseDeposit,
                getToleratedImprecision(),
                'baseDeposit error'
            );
            assertEq(rate, expectedPosition.rate, 'rate error');
            assertEq(epochId, expectedPosition.epochId, 'epoch error');
            assertEq(creationTimestamp, expectedPosition.creationTimestamp, 'creationTimestamp error');
            assertEq(optOutLoanId, expectedPosition.optOutLoanId, 'optOutLoanId error');
            assertEq(detachLoanId, expectedPosition.detachLoanId, 'detachLoanId error');
            assertApproxEqAbs(
                detachedAmounts.borrowed,
                expectedPosition.detached.borrowed,
                getToleratedImprecision(),
                'detached borrowed error'
            );
            assertApproxEqAbs(
                detachedAmounts.expectedAccruals,
                expectedPosition.detached.expectedAccruals,
                getToleratedImprecision(),
                'detached accruals error'
            );
            assertApproxEqAbs(
                reconfigured.depositLoanId,
                expectedPosition.reconfigured.depositLoanId,
                getToleratedImprecision(),
                'deposit loan id error'
            );
            assertApproxEqAbs(
                reconfigured.reconfiguredAmount,
                expectedPosition.reconfigured.reconfiguredAmount,
                getToleratedImprecision(),
                'reconfigured amount error'
            );
        }
    }

    function assertPositionGetters(
        uint256 positionId,
        uint256 expectedCurrentValue,
        uint256 expectedUnborrowedAmount,
        uint256 expectedBorrowedAmount
    ) internal {
        uint256 currentValue = RevolvingCreditLine(rclAddress).getPositionCurrentValue(positionId);
        assertApproxEqAbs(currentValue, expectedCurrentValue, getToleratedImprecision(), 'currentValue error');

        (uint256 unborrowedAmount, uint256 borrowedAmount) = RevolvingCreditLine(rclAddress).getPositionRepartition(
            positionId
        );
        assertApproxEqAbs(
            unborrowedAmount,
            expectedUnborrowedAmount,
            getToleratedImprecision(),
            'unborrowedAmount error'
        );
        assertApproxEqAbs(borrowedAmount, expectedBorrowedAmount, getToleratedImprecision(), 'borrowedAmount error');
    }

    function assertTickState(SimplifiedTick memory expectedTick, uint256 rate) internal {
        assertTickGlobals(expectedTick, rate);
        assertBaseEpochsState(expectedTick, rate);
        assertNewEpochsState(expectedTick, rate);
        assertDetachedState(expectedTick, rate);
        assertOptedOutDetachedState(expectedTick, rate);
    }

    /// @dev This assertion helper adjustes RAY value tolerance to the equivalent then WAD tolerated imprecision
    function assertTickStateMultiCycle(SimplifiedTick memory expectedTick, uint256 rate) internal {
        assertTickGlobalsMultiCycle(expectedTick, rate);
        assertBaseEpochsState(expectedTick, rate);
        assertNewEpochsState(expectedTick, rate);
        assertDetachedState(expectedTick, rate);
        assertOptedOutDetachedState(expectedTick, rate);
    }

    function assertTickGlobals(SimplifiedTick memory expectedTick, uint256 rate) private {
        (
            uint256 yieldFactor,
            uint256 currentEpochId,
            uint256 latestLoanId,
            uint256 optedOutPositionsCount,
            ,
            ,
            ,

        ) = RevolvingCreditLine(rclAddress).ticks(rate);
        (, uint256 loanStartEpochId) = RevolvingCreditLine(rclAddress).getTickLoanData(rate, latestLoanId);

        assertApproxEqAbs(yieldFactor, expectedTick.yieldFactor, getToleratedImprecision(), 'yieldFactor error');
        assertEq(loanStartEpochId, expectedTick.loanStartEpochId, 'loanStartEpochId error');
        assertEq(currentEpochId, expectedTick.currentEpochId, 'currentEpochId error');
        assertEq(latestLoanId, expectedTick.latestLoanId, 'latestLoanId error');
        assertEq(optedOutPositionsCount, expectedTick.optedOutPositionsCount, 'optedOutPositionsCount error');
    }

    /// @dev This assertion helper adjustes RAY value tolerance to the equivalent then WAD tolerated imprecision
    function assertTickGlobalsMultiCycle(SimplifiedTick memory expectedTick, uint256 rate) private {
        (
            uint256 yieldFactor,
            uint256 currentEpochId,
            uint256 latestLoanId,
            uint256 optedOutPositionsCount,
            ,
            ,
            ,

        ) = RevolvingCreditLine(rclAddress).ticks(rate);
        (, uint256 loanStartEpochId) = RevolvingCreditLine(rclAddress).getTickLoanData(rate, latestLoanId);

        assertApproxEqAbs(
            yieldFactor,
            expectedTick.yieldFactor,
            getToleratedImprecision() * 10 ** (27 - decimals - 1),
            'yieldFactor error'
        );
        assertEq(loanStartEpochId, expectedTick.loanStartEpochId, 'loanStartEpochId error');
        assertEq(currentEpochId, expectedTick.currentEpochId, 'currentEpochId error');
        assertEq(latestLoanId, expectedTick.latestLoanId, 'latestLoanId error');
        assertEq(optedOutPositionsCount, expectedTick.optedOutPositionsCount, 'optedOutPositionsCount error');
    }

    function assertBaseEpochsState(SimplifiedTick memory expectedTick, uint256 rate) internal {
        DataTypes.BaseEpochsAmounts memory baseEpochAmounts;
        (, , , , baseEpochAmounts, , , ) = RevolvingCreditLine(rclAddress).ticks(rate);

        uint256 adjustedDeposits = baseEpochAmounts.adjustedDeposits;
        uint256 baseEpochBorrowed = baseEpochAmounts.borrowed;
        uint256 baseEpochAvailable = baseEpochAmounts.available;
        uint256 adjustedOptedOut = baseEpochAmounts.adjustedOptedOut;
        uint256 positionsCount = baseEpochAmounts.positionsCount;

        assertApproxEqAbs(
            adjustedDeposits,
            expectedTick.baseEpochsAmounts.adjustedDeposits,
            getToleratedImprecision() * 500,
            'adjustedDeposits error'
        );
        assertApproxEqAbs(
            baseEpochBorrowed,
            expectedTick.baseEpochsAmounts.borrowed,
            getToleratedImprecision(),
            'base epoch borrowed error'
        );
        assertApproxEqAbs(
            baseEpochAvailable,
            expectedTick.baseEpochsAmounts.available,
            getToleratedImprecision(),
            'base epoch available error'
        );
        assertApproxEqAbs(
            adjustedOptedOut,
            expectedTick.baseEpochsAmounts.adjustedOptedOut,
            getToleratedImprecision(),
            'optedOut adjusted error'
        );
        assertEq(positionsCount, expectedTick.baseEpochsAmounts.positionsCount, 'base positions count error');
    }

    function assertNewEpochsState(SimplifiedTick memory expectedTick, uint256 rate) internal {
        DataTypes.NewEpochsAmounts memory newEpochsAmounts;
        (, , , , , newEpochsAmounts, , ) = RevolvingCreditLine(rclAddress).ticks(rate);

        uint256 newEpochsTotalAmountToBeAdjusted = newEpochsAmounts.toBeAdjusted;
        uint256 newEpochsBorrowed = newEpochsAmounts.borrowed;
        uint256 newEpochsAvailable = newEpochsAmounts.available;
        uint256 optedOut = newEpochsAmounts.optedOut;
        uint256 positionsCount = newEpochsAmounts.positionsCount;

        assertApproxEqAbs(
            newEpochsTotalAmountToBeAdjusted,
            expectedTick.newEpochsAmounts.toBeAdjusted,
            getToleratedImprecision(),
            'newEpochsTotalAmountToBeAdjusted error'
        );
        assertApproxEqAbs(
            newEpochsBorrowed,
            expectedTick.newEpochsAmounts.borrowed,
            getToleratedImprecision(),
            'borrowed error'
        );
        assertApproxEqAbs(
            newEpochsAvailable,
            expectedTick.newEpochsAmounts.available,
            getToleratedImprecision(),
            'available error'
        );
        assertEq(optedOut, expectedTick.newEpochsAmounts.optedOut, 'optedOut error');
        assertEq(positionsCount, expectedTick.newEpochsAmounts.positionsCount, 'new positions count error');
    }

    function assertDetachedState(SimplifiedTick memory expectedTick, uint256 rate) internal {
        DataTypes.TickDetachedAmounts memory detachedAmounts;
        (, , , , , , detachedAmounts, ) = RevolvingCreditLine(rclAddress).ticks(rate);

        uint256 detachedToBeAdjusted = detachedAmounts.toBeAdjusted;
        uint256 detachedBorrowed = detachedAmounts.borrowed;
        uint256 positionsCount = detachedAmounts.positionsCount;

        assertApproxEqAbs(
            detachedToBeAdjusted,
            expectedTick.detachedAmounts.toBeAdjusted,
            getToleratedImprecision(),
            'detached to be adjusted error'
        );
        assertApproxEqAbs(
            detachedBorrowed,
            expectedTick.detachedAmounts.borrowed,
            getToleratedImprecision(),
            'detached borrowed error'
        );
        assertEq(positionsCount, expectedTick.detachedAmounts.positionsCount, 'detached positions count error');
    }

    function assertOptedOutDetachedState(SimplifiedTick memory expectedTick, uint256 rate) internal {
        DataTypes.OptedOutDetachedAmounts memory optedOutDetachedAmounts;
        (, , , , , , , optedOutDetachedAmounts) = RevolvingCreditLine(rclAddress).ticks(rate);

        uint256 borrowedAmount = optedOutDetachedAmounts.borrowed;
        uint256 endOfLoanValue = optedOutDetachedAmounts.endOfLoanValue;

        assertApproxEqAbs(
            borrowedAmount,
            expectedTick.optedOutDetachedAmounts.borrowed,
            getToleratedImprecision(),
            'opted out detached borrowed error'
        );
        assertApproxEqAbs(
            endOfLoanValue,
            expectedTick.optedOutDetachedAmounts.endOfLoanValue,
            getToleratedImprecision(),
            'opted out detached end of loan value error'
        );
    }

    function assertRCLState(
        DataTypes.PoolPhase expectedPhase,
        uint256 expectedTotalBorrowed,
        uint256 expectedTotalToBeRepaid
    ) internal {
        assertEq(uint256(RevolvingCreditLine(rclAddress).poolPhase()), uint256(expectedPhase), 'poolPhase error');
        assertApproxEqAbs(
            RevolvingCreditLine(rclAddress).totalBorrowed(),
            expectedTotalBorrowed,
            getToleratedImprecision(),
            'totalBorrowed error'
        );
        assertApproxEqAbs(
            RevolvingCreditLine(rclAddress).totalToBeRepaid(),
            expectedTotalToBeRepaid,
            getToleratedImprecision(),
            'toBeRepaid error'
        );
    }

    function assertCurrentLoan(
        uint256 expectedCurrentLoanId,
        uint256 expectedCurrentLoanMaturity,
        uint256 expectedNonStandardProcedureTimestamp,
        uint256 expectedLateRepayTimeDelta,
        uint256 expectedLateRepayFeeRate,
        uint256 expectedEarlyRepayTimeDelta,
        uint256 expectedInterestFeesRate
    ) internal {
        (
            uint256 id,
            uint256 maturity,
            uint256 nonStandardProcedureTimestamp,
            uint256 lateRepayTimeDelta,
            uint256 lateRepayFeeRate,
            uint256 earlyRepayTimeDelta,
            uint256 interestFeesRate
        ) = RevolvingCreditLine(rclAddress).currentLoan();
        assertEq(id, expectedCurrentLoanId, 'currentLoanId error');
        assertEq(maturity, expectedCurrentLoanMaturity, 'loan maturity error');
        assertEq(
            nonStandardProcedureTimestamp,
            expectedNonStandardProcedureTimestamp,
            'loan nonStandardProcedureTimestamp error'
        );
        assertEq(lateRepayTimeDelta, expectedLateRepayTimeDelta, 'loan lateRepayTimeDelta error');
        assertEq(lateRepayFeeRate, expectedLateRepayFeeRate, 'loan lateRepayFeeRate error');
        assertEq(earlyRepayTimeDelta, expectedEarlyRepayTimeDelta, 'loan earlyRepayTimeDelta error');
        assertEq(interestFeesRate, expectedInterestFeesRate, 'loan interestFeesRate error');
    }

    function assertLoanWithId(
        uint256 loanId,
        uint256 expectedCurrentLoanMaturity,
        uint256 expectedNonStandardProcedureTimestamp,
        uint256 expectedLateRepayTimeDelta,
        uint256 expectedLateRepayFeeRate,
        uint256 expectedEarlyRepayTimeDelta,
        uint256 expectedInterestFeesRate
    ) internal {
        (
            uint256 id,
            uint256 maturity,
            uint256 nonStandardProcedureTimestamp,
            uint256 lateRepayTimeDelta,
            uint256 lateRepayFeeRate,
            uint256 earlyRepayTimeDelta,
            uint256 interestFeesRate
        ) = RevolvingCreditLine(rclAddress).loans(loanId);
        assertEq(id, loanId, 'loan id error');
        assertEq(maturity, expectedCurrentLoanMaturity, 'loan maturity error');
        assertEq(
            nonStandardProcedureTimestamp,
            expectedNonStandardProcedureTimestamp,
            'loan nonStandardProcedureTimestamp error'
        );
        assertEq(lateRepayTimeDelta, expectedLateRepayTimeDelta, 'loan lateRepayTimeDelta error');
        assertEq(lateRepayFeeRate, expectedLateRepayFeeRate, 'loan lateRepayFeeRate error');
        assertEq(earlyRepayTimeDelta, expectedEarlyRepayTimeDelta, 'loan earlyRepayTimeDelta error');
        assertEq(interestFeesRate, expectedInterestFeesRate, 'loan interestFeesRate error');
    }

    function assertEpochState(
        uint256 expectedPositionsCount,
        uint256 rate,
        uint256 epochId,
        uint256 expectedBorrowed,
        uint256 expectedAccruals,
        uint256 expectedLoanId,
        uint256 expectedPrecedingLoanId,
        uint256 expectedDeposited,
        bool expectedIsBaseEpoch
    ) internal {
        {
            (uint256 deposited, uint256 borrowed, uint256 accruals, uint256 loanId, , , ) = RevolvingCreditLine(
                rclAddress
            ).getEpoch(rate, epochId);
            assertApproxEqAbs(borrowed, expectedBorrowed, getToleratedImprecision(), 'borrowed error');
            assertApproxEqAbs(accruals, expectedAccruals, getToleratedImprecision(), 'endOfLoanAccruedYield error');
            assertEq(loanId, expectedLoanId, 'loanId error');
            assertEq(deposited, expectedDeposited, 'deposited error');
        }
        {
            (, , , , bool isBaseEpoch, uint256 precedingLoanId, uint256 positionsCount) = RevolvingCreditLine(
                rclAddress
            ).getEpoch(rate, epochId);
            assertEq(isBaseEpoch, expectedIsBaseEpoch, 'isBaseEpoch error');
            assertEq(precedingLoanId, expectedPrecedingLoanId, 'preceding loan id error');
            assertEq(positionsCount, expectedPositionsCount, 'positions count error');
        }
    }

    function assertDetachEventApprox(
        uint256 eventIndex,
        uint256 expectedPositionId,
        uint256 expectedReceivedAmount,
        uint256 expectedWithdrawalFees,
        Vm.Log[] memory entries
    ) internal {
        (uint256 receivedAmount, uint256 managementFees) = abi.decode(entries[eventIndex].data, (uint256, uint256));
        assertEq(
            entries[eventIndex].topics[0],
            keccak256('Detached(uint256,uint256,uint256)'),
            'DetachEvent sig error'
        );
        assertEq(entries[eventIndex].topics[1], bytes32(expectedPositionId), 'DetachEvent positionId error');
        assertApproxEqAbs(receivedAmount, expectedReceivedAmount, 5, 'DetachEvent receivedAmount error');
        assertApproxEqAbs(managementFees, expectedWithdrawalFees, 5, 'DetachEvent managementFees error');
    }

    function assertDepositedEvent(
        uint256 eventIndex,
        uint256 expectedPositionId,
        address expectedReceiver,
        uint256 expectedAmount,
        uint256 expectedRate,
        uint256 expectedEpochId,
        Vm.Log[] memory entries
    ) internal {
        (address receiver, uint256 amount, uint256 rate, uint256 epochId) = abi.decode(
            entries[eventIndex].data,
            (address, uint256, uint256, uint256)
        );
        assertEq(
            entries[eventIndex].topics[0],
            keccak256('Deposited(uint256,address,uint256,uint256,uint256)'),
            'DepositedEvent sig error'
        );
        assertEq(entries[eventIndex].topics[1], bytes32(expectedPositionId), 'DepositedEvent positionId error');
        assertEq(receiver, expectedReceiver, 'DepositedEvent receiver error');
        assertEq(amount, expectedAmount, 'DepositedEvent amount error');
        assertEq(rate, expectedRate, 'DepositedEvent rate error');
        assertEq(epochId, expectedEpochId, 'DepositedEvent epochId error');
    }

    function assertWithdrawnEventApprox(
        uint256 eventIndex,
        uint256 expectedPositionId,
        uint256 expectedAmountToWithdraw,
        uint256 expectedReceivedAmount,
        uint256 expectedWithdrawalFees,
        Vm.Log[] memory entries
    ) internal {
        (uint256 amountToWithdraw, uint256 receivedAmount, uint256 managementFees) = abi.decode(
            entries[eventIndex].data,
            (uint256, uint256, uint256)
        );
        assertEq(
            entries[eventIndex].topics[0],
            keccak256('Withdrawn(uint256,uint256,uint256,uint256)'),
            'WithdrawnEvent sig error'
        );
        assertEq(entries[eventIndex].topics[1], bytes32(expectedPositionId), 'WithdrawnEvent positionId error');
        assertApproxEqAbs(receivedAmount, expectedReceivedAmount, 100, 'WithdrawnEvent receivedAmount error');
        assertApproxEqAbs(managementFees, expectedWithdrawalFees, 100, 'WithdrawnEvent withdrawalFees error');
        assertApproxEqAbs(amountToWithdraw, expectedAmountToWithdraw, 100, 'WithdrawnEvent amountToWithdraw error');
    }

    function assertERC20Transfer(
        uint256 eventIndex,
        address from,
        address to,
        uint256 expectedAmount,
        Vm.Log[] memory entries
    ) internal {
        uint256 receivedAmount = abi.decode(entries[eventIndex].data, (uint256));
        assertEq(entries[eventIndex].topics[0], keccak256('Transfer(address,address,uint256)'), 'Transfer sig error');
        assertEq(entries[eventIndex].topics[1], bytes32(uint256(uint160(from))), 'Transfer from error');
        assertEq(entries[eventIndex].topics[2], bytes32(uint256(uint160(to))), 'Transferto error');
        assertApproxEqAbs(receivedAmount, expectedAmount, 100, 'Transfer amount error');
    }

    function assertTickRepaidEventApprox(
        uint256 eventIndex,
        uint256 expectedRate,
        uint256 expectedAvailableAmount,
        Vm.Log[] memory entries
    ) internal {
        (uint256 rate, uint256 availableAmount) = abi.decode(entries[eventIndex].data, (uint256, uint256));
        assertEq(entries[eventIndex].topics[0], keccak256('TickRepaid(uint256,uint256)'), 'TickRepaid sig error');
        assertApproxEqAbs(rate, expectedRate, 100, 'TickRepaid rate error');
        assertApproxEqAbs(availableAmount, expectedAvailableAmount, 100, 'TickRepaid availableAmount error');
    }

    function assertRepaidEventApprox(
        uint256 eventIndex,
        uint256 expectedRepaidAmount,
        uint256 expectedInterestFees,
        Vm.Log[] memory entries
    ) internal {
        (uint256 repaidAmount, uint256 fees) = abi.decode(entries[eventIndex].data, (uint256, uint256));
        assertEq(entries[eventIndex].topics[0], keccak256('Repaid(uint256,uint256)'), 'Repaid sig error');
        assertApproxEqAbs(repaidAmount, expectedRepaidAmount, 1000, ' Repaid repaidAmount error');
        assertApproxEqAbs(fees, expectedInterestFees, 10, 'Repaid interest fees error');
    }

    function assertExitedEventApprox(
        uint256 eventIndex,
        uint256 expectedPositionId,
        bool expectedIsFullyExited,
        uint256 expectedUnborrowedAmount,
        uint256 expectedBorrowedAmountToExit,
        uint256 expectedReceivedAmount,
        uint256 expectedExitFees,
        Vm.Log[] memory entries
    ) internal {
        (
            bool isFullyExited,
            uint256 unborrowedAmount,
            uint256 borrowedAmountToExit,
            uint256 receivedAmount,
            uint256 exitFees
        ) = abi.decode(entries[eventIndex].data, (bool, uint256, uint256, uint256, uint256));
        assertEq(
            entries[eventIndex].topics[0],
            keccak256('Exited(uint256,bool,uint256,uint256,uint256,uint256)'),
            'Exited sig error'
        );
        assertEq(entries[eventIndex].topics[1], bytes32(expectedPositionId), 'Exited positionId error');
        assertTrue(expectedIsFullyExited == isFullyExited, 'Exit amount error');
        assertApproxEqAbs(unborrowedAmount, expectedUnborrowedAmount, 1000, ' Exited unborrowedAmount error');
        assertApproxEqAbs(
            borrowedAmountToExit,
            expectedBorrowedAmountToExit,
            1000,
            'Exited borrowedAmountToExit error'
        );
        assertApproxEqAbs(receivedAmount, expectedReceivedAmount, 1000, 'Exited receivedAmount error');
        assertApproxEqAbs(exitFees, expectedExitFees, 100, 'Exited exitFees error');
    }

    function assertReconfiguredEvent(
        uint256 eventIndex,
        uint256 expectedPositionId,
        uint256 expectedNewPositionId,
        address expectedReceiver,
        uint256 expectedAmount,
        uint256 expectedRate,
        Vm.Log[] memory entries
    ) internal {
        (uint256 newPositionId, address receiver, uint256 amount, uint256 rate) = abi.decode(
            entries[eventIndex].data,
            (uint256, address, uint256, uint256)
        );
        assertEq(
            entries[eventIndex].topics[0],
            keccak256('Reconfigured(uint256,uint256,address,uint256,uint256)'),
            'Reconfigured sig error'
        );
        assertEq(entries[eventIndex].topics[1], bytes32(expectedPositionId), 'ReconfiguredEvent positionId error');
        assertEq(newPositionId, expectedNewPositionId, 'ReconfiguredEvent amount error');
        assertEq(receiver, expectedReceiver, 'ReconfiguredEvent receiver error');
        assertEq(amount, expectedAmount, 'ReconfiguredEvent amount error');
        assertEq(rate, expectedRate, 'ReconfiguredEvent rate error');
    }

    function assertFees(
        uint256 expectedTotalfeesInPool,
        uint256 expectedTotalFeesAvailable,
        CentralFeesController feesController
    ) internal {
        assertApproxEqAbs(
            feesController.getTotalFeesAvailableForTokenGovernance(getToken()),
            expectedTotalFeesAvailable,
            100
        );
        assertApproxEqAbs(feesController.getTotalFeesInPool(getPool()), expectedTotalfeesInPool, 100);
    }

    function getToleratedImprecision() internal virtual returns (uint256);

    function getPool() internal virtual returns (address);

    function getToken() internal virtual returns (address);
}
