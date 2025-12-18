// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderDetachTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    ///@dev using storage to avoid stack too deep
    uint256 positionId;
    uint256 expectedYieldFactor;
    uint256 expectedBorrowNewEpoch;
    uint256 withdrawalFees;

    uint256 withdrawalFeesOne;
    uint256 withdrawalFeesTwo;

    uint256 borrowFees;
    uint256 interestFees;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderDetachTest contract');
    }

    function testDetachFreezePeriodRevert(uint256 freezePeriod) public {
        freezePeriod = bound(freezePeriod, loanDuration / 2, loanDuration - 1);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.setFreezePeriod(freezePeriod);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);
        skip(loanDuration - freezePeriod + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_LOAN_IN_ROLLOVER_PERIOD.selector);
        revolvingCreditLineInstance.detach(positionId);

        skip(freezePeriod);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachPositionNotLenderRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(governance, governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachStartPositionNonStandardRepaymentBeforeTimelockKicksIn(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timelock,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timelock = bound(timelock, 1 days, 365 days);
        timeDelta = bound(timeDelta, 0, timelock);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);

        vm.stopPrank();

        skip(timeDelta);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    toBeAdjusted: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p),
                    borrowed: borrowAmount,
                    positionsCount: 1
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
    }

    function testDetachPositionNotOwnerRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachPositionNonStandardRepaymentAfterTimelockPeriodRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        skip(10 days);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(abi.encodeWithSelector(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector));
        revolvingCreditLineInstance.detach(positionId);
    }

    function testMultipleDetachRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_FULLY_BORROWED.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachFullyBorrowedPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_FULLY_BORROWED.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachNotBorrowedPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testUpdateRateDetachedPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.updateRate(positionId, _10p);
    }

    function testWithdrawDetachedPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testRemainingAmountTooLowDetachRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, (3 * minDepositAmount) / 2);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachAmountTooLowRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 3 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, depositAmount - minDepositAmount / 2, depositAmount - 100);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.detach(positionId);
    }

    function testDetachBaseEpochSinglePosition(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.detach(positionId);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            depositAmount - borrowAmount - withdrawalFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, withdrawalFees, 100, 'returned fees error');

        assertERC20Transfer({
            eventIndex: 1,
            from: custodian,
            to: rclAddress,
            expectedAmount: depositAmount - borrowAmount,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 3,
            from: rclAddress,
            to: lenderOne,
            expectedAmount: depositAmount - borrowAmount - withdrawalFees,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)
        });
        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p),
                    borrowed: borrowAmount
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        skip(loanDuration - timeDelta);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        skip(1 days);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, 1 days, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachBaseEpochMultiplePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)
        });
        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount * 2, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount / 2,
                    available: depositAmount - borrowAmount / 2,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration, _5p),
                    borrowed: borrowAmount / 2
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });
        skip(loanDuration - timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });
        skip(1 days);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, 1 days, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDetachedBaseEpochSinglePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: (borrowAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)).div(
                            RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                            RAY
                        ),
                    borrowed: 0,
                    available: borrowAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDetachedBaseEpochMultiplePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount * 2, RAY) -
                    accrualsForDown(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate).div(
                        depositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (borrowAmount /
                            2 +
                            accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                            accrualsForDown(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate)).div(
                                RAY +
                                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount * 2, RAY) -
                                    accrualsForDown(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate).div(
                                        depositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: depositAmount +
                        borrowAmount /
                        2 +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayDetachedBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 0, 365 days);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });

            skip(loanDuration - timeDelta + timeDeltaIntoLateRepay);
            vm.prank(borrower, borrower);
            revolvingCreditLineInstance.repay();
        }
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertLoanWithId({
            loanId: 1,
            expectedCurrentLoanMaturity: loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: timeDeltaIntoLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        expectedYieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        interestFees =
            accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: (borrowAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                        interestFees).div(expectedYieldFactor, RAY),
                    borrowed: 0,
                    available: borrowAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                        interestFees,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayFurtherBorrowDetachedBaseEpochPositionTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 6, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount / 3);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFees = (depositAmount - borrowAmount / 2).mulUp(withdrawalFeesRate);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        expectedYieldFactor =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(2 * depositAmount, RAY) +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).div(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount + borrowAmount / 2,
                    available: depositAmount - borrowAmount - borrowAmount / 2,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration, _5p),
                    borrowed: borrowAmount / 2
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor -
                    (accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate) +
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate)).div(
                            depositAmount,
                            RAY
                        ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (borrowAmount /
                            2 +
                            accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                            accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate)).div(
                                expectedYieldFactor -
                                    (accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate) +
                                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(
                                            interestFeesRate
                                        )).div(depositAmount, RAY),
                                RAY
                            ),
                    borrowed: 0,
                    available: borrowAmount /
                        2 +
                        depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
                        accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount).mulUp(borrowingFeesRate);
        interestFees =
            accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testFullWithdrawDetachedBaseEpochPositionAfterRepay(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFeesOne = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);

        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
        withdrawalFeesTwo = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).mulUp(withdrawalFeesRate);
        entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertLoanWithId({
            loanId: 1,
            expectedCurrentLoanMaturity: loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        expectedYieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFeesOne + withdrawalFeesTwo + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowAgainDetachedBaseEpochPositionAfterRepay(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        uint256 expectedFirstLoanYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY);
        uint256 expectedAdjustedDeposits = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).divDown(
                expectedFirstLoanYieldFactor,
                RAY
            );

        /// @dev higher imprecision tolerance for RAY values when two loan cycles compound
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedFirstLoanYieldFactor +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(expectedAdjustedDeposits, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: borrowAmount,
                    available: accrualsForDown(borrowAmount, loanDuration, _5p) -
                        accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: borrowAmount
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
                accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: borrowAmount
        });

        borrowFees = (borrowAmount * 2).mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOldDetachedBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowOne = bound(borrowOne, minDepositAmount * 2, depositAmount - 2 * minDepositAmount);
        borrowTwo = bound(borrowTwo, minDepositAmount, borrowOne - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);

        token.mint(governance, getToleratedImprecision());

        /// @dev deposit dust due to imprecision
        vm.startPrank(governance, governance);
        token.approve(custodian, getToleratedImprecision());
        revolvingCreditLineInstance.CUSTODIAN().exceptionalDeposit(getToleratedImprecision());
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        withdrawalFeesOne = (depositAmount - borrowOne).mulUp(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowOne - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        withdrawalFeesTwo = (borrowOne +
            accrualsForDown(borrowOne, loanDuration, _5p) -
            accrualsForDown(borrowOne, loanDuration, _5p).mul(interestFeesRate) -
            borrowTwo).mulUp(withdrawalFeesRate);

        entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: borrowOne +
                accrualsForDown(borrowOne, loanDuration, _5p) -
                accrualsForDown(borrowOne, loanDuration, _5p).mul(interestFeesRate) -
                borrowTwo -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });
        {
            uint256 firstExpectedYieldFactor = RAY +
                accrualsForDown(borrowOne, loanDuration, _5p).divDown(depositAmount, RAY);
            uint256 expectedAdjustedDeposited = (borrowOne +
                accrualsForDown(borrowOne, loanDuration, _5p) -
                accrualsForDown(borrowOne, loanDuration, _5p).mul(interestFeesRate)).divDown(
                    firstExpectedYieldFactor,
                    RAY
                );
            uint256 secondExpectedYieldFactor = firstExpectedYieldFactor +
                accrualsForDown(borrowTwo, loanDuration, _5p).divDown(expectedAdjustedDeposited, RAY);
            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: secondExpectedYieldFactor,
                    loanStartEpochId: 1,
                    currentEpochId: 2,
                    latestLoanId: 2,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 0,
                        adjustedDeposits: 0,
                        borrowed: 0,
                        available: 0,
                        adjustedOptedOut: 0
                    }),
                    newEpochsAmounts: DataTypes.NewEpochsAmounts({
                        positionsCount: 0,
                        toBeAdjusted: 0,
                        borrowed: 0,
                        available: 0,
                        optedOut: 0,
                        reconfigured: 0
                    }),
                    detachedAmounts: DataTypes.TickDetachedAmounts({
                        positionsCount: 1,
                        toBeAdjusted: borrowTwo + accrualsForDown(borrowTwo, loanDuration, _5p),
                        borrowed: borrowTwo
                    }),
                    optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
                }),
                rate: _5p
            });
        }
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowTwo,
                    expectedAccruals: accrualsForDown(borrowTwo, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo + accrualsForDown(borrowTwo, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowTwo
        });
        skip(loanDuration - timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo + accrualsForDown(borrowTwo, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowTwo
        });

        borrowFees = (borrowOne + borrowTwo).mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowOne, loanDuration, _5p).mulDown(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFeesOne + withdrawalFeesTwo + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOptedOutBaseEpochSinglePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFeesOne = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount,
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
                })
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, 2 * timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        skip(loanDuration - 2 * timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFeesTwo = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).mulUp(withdrawalFeesRate);

        entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        borrowFees = borrowAmount.mul(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFeesOne + withdrawalFeesTwo,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOptedOutBaseEpochMultiplePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFeesOne = (depositAmount - borrowAmount / 2).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(2 * depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount / 2,
                    available: depositAmount - borrowAmount / 2,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    endOfLoanValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                })
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, 2 * timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });
        skip(loanDuration - 2 * timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(2 * depositAmount, RAY) -
                    accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                        accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFeesTwo = (borrowAmount /
            2 +
            accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
            accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate)).mul(withdrawalFeesRate);

        entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration, _5p).mul(interestFeesRate) -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFeesOne + withdrawalFeesTwo,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOptOutDetachedBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFeesOne = (depositAmount - borrowAmount).mul(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });
        skip(timeDelta);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount,
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
                })
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, 2 * timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        skip(loanDuration - timeDelta * 2);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 0,
                    adjustedDeposits: 0,
                    borrowed: 0,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFeesTwo = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).mul(withdrawalFeesRate);

        entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFeesOne + withdrawalFeesTwo,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachNewEpochSinglePosition(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount, maxBorrowableAmount / 2);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne);
        depositTwo = bound(depositTwo, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowTwo = bound(
            borrowTwo,
            depositOne - borrowOne + minDepositAmount,
            depositOne - borrowOne + depositTwo - minDepositAmount
        );
        timeDelta = bound(timeDelta, 0, loanDuration / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositTwo + depositOne - borrowOne - borrowTwo).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositTwo + depositOne - borrowOne - borrowTwo - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            depositTwo + depositOne - borrowOne - borrowTwo - withdrawalFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, withdrawalFees, 100, 'returned fees error');

        expectedYieldFactor =
            RAY +
            accrualsForDown(borrowOne, loanDuration, _5p).div(depositOne, RAY) +
            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).div(depositOne, RAY);

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowOne + borrowTwo,
            expectedTotalToBeRepaid: borrowOne +
                borrowTwo +
                accrualsForDown(borrowOne, loanDuration, _5p) +
                accrualsForDown(borrowTwo, loanDuration - timeDelta, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        expectedBorrowNewEpoch = borrowTwo - (depositOne - borrowOne);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositOne,
                    borrowed: depositOne,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowTwo -
                        (depositOne - borrowOne) +
                        accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p),
                    borrowed: expectedBorrowNewEpoch
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: expectedBorrowNewEpoch,
                    expectedAccruals: accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: expectedBorrowNewEpoch
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, 2 * timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: expectedBorrowNewEpoch
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: false
        });
        borrowFees = (borrowOne + borrowTwo).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachNewEpochMultiplePosition(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, 2 * depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount + minDepositAmount,
            expectedTotalToBeRepaid: borrowAmount +
                minDepositAmount +
                accrualsForDown(minDepositAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2,
                    available: depositAmount - borrowAmount / 2,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta * 2, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDetachedNewEpochSinglePosition(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount, maxBorrowableAmount / 2);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne);
        depositTwo = bound(depositTwo, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowTwo = bound(
            borrowTwo,
            depositOne - borrowOne + minDepositAmount,
            depositOne - borrowOne + depositTwo - minDepositAmount
        );
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        withdrawalFees = (depositTwo + depositOne - borrowOne - borrowTwo).mul(withdrawalFeesRate);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: depositTwo + depositOne - borrowOne - borrowTwo - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }

        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        expectedYieldFactor =
            RAY +
            accrualsForDown(borrowOne, loanDuration, _5p).div(depositOne, RAY) +
            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).div(depositOne, RAY) -
            (accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mulUp(interestFeesRate).div(
                    depositOne,
                    RAY
                );

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        expectedBorrowNewEpoch = borrowTwo - (depositOne - borrowOne);

        ///NOTE: adjustedDeposits needs an increased precision tolerance. to be investigated
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositOne +
                        (expectedBorrowNewEpoch +
                            accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) -
                            accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p).mul(
                                interestFeesRate
                            )).divDown(expectedYieldFactor, RAY),
                    borrowed: 0,
                    available: expectedBorrowNewEpoch +
                        accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                        depositOne +
                        accrualsForDown(borrowOne, loanDuration, _5p) +
                        accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p) -
                        accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
                        (accrualsForUp(borrowOne, loanDuration, _5p) +
                            accrualsForUp(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mulUp(
                                interestFeesRate
                            ),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: expectedBorrowNewEpoch,
                    expectedAccruals: accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) -
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) -
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: false
        });

        interestFees =
            accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            (accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mulUp(interestFeesRate);
        borrowFees = (borrowOne + borrowTwo).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDetachedNewEpochMultiplePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, 2 * depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mulUp(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                        minDepositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 3,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount +
                            2 *
                            accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                            2 *
                            accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
                            borrowAmount /
                            2).divDown(
                                RAY +
                                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                                        minDepositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
                        depositAmount +
                        2 *
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                        2 *
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
                        borrowAmount /
                        2,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        interestFees =
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            (accrualsForUp(minDepositAmount, loanDuration, _5p)).mulUp(interestFeesRate);
        borrowFees = (minDepositAmount + borrowAmount).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayDetachedNewEpochPosition(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositOne = bound(depositOne, minDepositAmount, maxBorrowableAmount / 2);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne);
        depositTwo = bound(depositTwo, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowTwo = bound(
            borrowTwo,
            depositOne - borrowOne + minDepositAmount,
            depositOne - borrowOne + depositTwo - minDepositAmount
        );
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, 365 days);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            withdrawalFees = (depositTwo + depositOne - borrowOne - borrowTwo).mul(withdrawalFeesRate);

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: depositTwo + depositOne - borrowOne - borrowTwo - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });

            vm.recordLogs();
            skip(loanDuration - 2 * timeDelta + timeDeltaIntoLateRepay);
            vm.prank(borrower, borrower);
            revolvingCreditLineInstance.repay();
            entries = vm.getRecordedLogs();
            assertRepaidEventApprox({
                eventIndex: 3,
                expectedRepaidAmount: borrowOne +
                    borrowTwo +
                    accrualsForUp(borrowOne, loanDuration, _5p) +
                    accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) +
                    accrualsForDown(borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
                    accrualsForUp(borrowTwo, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                    (accrualsForUp(borrowOne, loanDuration, _5p) +
                        accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
                        accrualsForUp(borrowTwo, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(interestFeesRate),
                expectedInterestFees: (accrualsForUp(borrowOne, loanDuration, _5p) +
                    accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) +
                    accrualsForDown(borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
                    accrualsForUp(borrowTwo, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(interestFeesRate),
                entries: entries
            });
        }
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertLoanWithId({
            loanId: 1,
            expectedCurrentLoanMaturity: loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: timeDeltaIntoLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        expectedYieldFactor =
            RAY +
            accrualsForDown(borrowOne, loanDuration, _5p).div(depositOne, RAY) +
            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).div(depositOne, RAY) +
            accrualsForDown(borrowOne + depositOne - borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate).div(
                depositOne,
                RAY
            ) -
            (accrualsForDown(borrowOne, loanDuration, _5p) +
                accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p) +
                accrualsForDown(borrowOne + depositOne - borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate))
                .mul(interestFeesRate)
                .div(depositOne, RAY);

        expectedBorrowNewEpoch = borrowTwo - (depositOne - borrowOne);

        uint256 expectedAdjustedDeposits = depositOne +
            (expectedBorrowNewEpoch +
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                (accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                    accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(
                        interestFeesRate
                    )).divDown(expectedYieldFactor, RAY);

        uint256 expectedAvailable = borrowTwo -
            (depositOne - borrowOne) +
            accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
            accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
            depositOne +
            accrualsForDown(borrowOne, loanDuration, _5p) +
            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p) +
            accrualsForDown(depositOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
            (accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
                accrualsForDown(borrowOne, loanDuration, _5p) +
                accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(interestFeesRate);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: 0,
                    available: expectedAvailable,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: expectedBorrowNewEpoch,
                    expectedAccruals: accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                (accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                    accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(
                        interestFeesRate
                    ),
            expectedUnborrowedAmount: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                (accrualsForDown(expectedBorrowNewEpoch, loanDuration - timeDelta, _5p) +
                    accrualsForDown(expectedBorrowNewEpoch, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(
                        interestFeesRate
                    ),
            expectedBorrowedAmount: 0
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: false
        });

        interestFees = (accrualsForUp(borrowOne, loanDuration, _5p) +
            accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) +
            accrualsForDown(borrowOne, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
            accrualsForUp(borrowTwo, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mul(interestFeesRate);
        borrowFees = (borrowOne + borrowTwo).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayFurtherBorrowDetachedNewEpochPositionTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount - borrowAmount / 2);

        expectedYieldFactor = RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                        accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        vm.recordLogs();
        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();
        assertRepaidEventApprox({
            eventIndex: 4,
            expectedRepaidAmount: minDepositAmount +
                borrowAmount +
                depositAmount -
                borrowAmount /
                2 +
                accrualsForUp(minDepositAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p) -
                (accrualsForUp(minDepositAmount, loanDuration, _5p) +
                    accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) +
                    accrualsForUp(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(
                        interestFeesRate
                    ),
            expectedInterestFees: (accrualsForUp(minDepositAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(
                    interestFeesRate
                ),
            entries: entries
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor -
                    accrualsForUp(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 3,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount +
                            borrowAmount /
                            2 +
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) +
                            accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p) -
                            (accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) +
                                accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p))
                                .mul(interestFeesRate)).div(
                                expectedYieldFactor -
                                    accrualsForUp(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                                        minDepositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        depositAmount +
                        borrowAmount /
                        2 +
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p) -
                        (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) +
                            accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(
                                interestFeesRate
                            ),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        interestFees = (accrualsForUp(minDepositAmount, loanDuration, _5p) +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) +
            accrualsForDown(depositAmount - borrowAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(interestFeesRate);
        borrowFees = (minDepositAmount + borrowAmount + depositAmount - borrowAmount / 2).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testFullWithdrawDetachedNewEpochPositionAfterRepay(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount, maxBorrowableAmount / 2);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne);
        depositTwo = bound(depositTwo, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowTwo = bound(
            borrowTwo,
            depositOne - borrowOne + minDepositAmount,
            depositOne - borrowOne + depositTwo - minDepositAmount
        );
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFeesOne = (depositTwo + depositOne - borrowOne - borrowTwo).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositTwo + depositOne - borrowOne - borrowTwo - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        vm.recordLogs();
        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowOne +
                borrowTwo +
                accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowOne, loanDuration, _5p) + accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p))
                    .mul(interestFeesRate),
            expectedInterestFees: (accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p)).mul(interestFeesRate),
            entries: entries
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFeesTwo = (borrowTwo -
            (depositOne - borrowOne) +
            accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p) -
            accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p).mul(interestFeesRate))
            .mul(withdrawalFeesRate);

        entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: borrowTwo -
                (depositOne - borrowOne) +
                accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p).mul(
                    interestFeesRate
                ) -
                withdrawalFeesTwo,
            expectedWithdrawalFees: withdrawalFeesTwo,
            entries: entries
        });

        expectedYieldFactor =
            RAY +
            accrualsForDown(borrowOne, loanDuration, _5p).div(depositOne, RAY) +
            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).div(depositOne, RAY) -
            (accrualsForDown(borrowOne, loanDuration, _5p) +
                accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mul(interestFeesRate).div(
                    depositOne,
                    RAY
                );

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositOne,
                    borrowed: 0,
                    available: depositOne +
                        accrualsForDown(borrowOne, loanDuration, _5p) +
                        accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p) -
                        (accrualsForDown(borrowOne, loanDuration, _5p) +
                            accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mul(
                                interestFeesRate
                            ),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: accrualsForDown(0, 0, 0)}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: false
        });

        borrowFees = (borrowOne + borrowTwo).mul(borrowingFeesRate);
        interestFees =
            (accrualsForDown(borrowOne, loanDuration, _5p) +
                accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p)).mul(interestFeesRate) +
            accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFeesOne + withdrawalFeesTwo + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDetachedNewEpochPositionPartialTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount / 2).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        expectedYieldFactor = RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2,
                    available: depositAmount - borrowAmount / 2,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({
                    positionsCount: 1,
                    toBeAdjusted: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2
                }),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        skip(loanDuration - 2 * timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                        minDepositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 3,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount +
                            borrowAmount /
                            2 +
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate)).div(
                                expectedYieldFactor -
                                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                                        minDepositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        depositAmount +
                        borrowAmount /
                        2 +
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                        (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        interestFees =
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowAgainDetachedNewEpochPositionAfterRepay(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = (depositAmount - borrowAmount).mul(interestFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        uint256 expectedFirstYieldFactor = RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(minDepositAmount, RAY);
        uint256 expectedAdjustedDeposits = minDepositAmount +
            (borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate)).divUp(
                    expectedFirstYieldFactor,
                    RAY
                );
        uint256 expectedSecondYieldFactor = expectedFirstYieldFactor +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(expectedAdjustedDeposits, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedSecondYieldFactor,
                loanStartEpochId: 2,
                currentEpochId: 3,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: borrowAmount,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                        (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        uint256 totalAvailableAmount = borrowAmount +
            minDepositAmount +
            accrualsForDown(minDepositAmount, loanDuration, _5p) +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
            (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).mul(interestFeesRate);
        uint256 positionBorrowedAmount = borrowAmount
            .mul(
                borrowAmount +
                    accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                    accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate)
            )
            .div(totalAvailableAmount);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
                positionBorrowedAmount,
            expectedBorrowedAmount: positionBorrowedAmount
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
                accrualsForDown(positionBorrowedAmount, timeDelta, _5p),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
                positionBorrowedAmount,
            expectedBorrowedAmount: positionBorrowedAmount
        });

        borrowFees = (borrowAmount * 2 + minDepositAmount).mul(borrowingFeesRate);
        interestFees =
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOldDetachedNewEpochPosition(
        uint256 depositAmount,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 6, maxBorrowableAmount / 3);
        borrowOne = bound(borrowOne, minDepositAmount * 4, depositAmount - minDepositAmount);
        borrowTwo = bound(borrowTwo, minDepositAmount * 3, borrowOne - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);
        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        withdrawalFeesOne = (depositAmount - borrowOne).mul(withdrawalFeesRate);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: depositAmount - borrowOne - withdrawalFeesOne,
                expectedWithdrawalFees: withdrawalFeesOne,
                entries: entries
            });
        }

        skip(loanDuration - 2 * timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);

        uint256 totalAvailableAmount = minDepositAmount +
            borrowOne +
            accrualsForDown(minDepositAmount, loanDuration, _5p) +
            accrualsForDown(borrowOne, loanDuration - timeDelta, _5p) -
            (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                accrualsForDown(borrowOne, loanDuration - timeDelta, _5p)).mul(interestFeesRate);
        uint256 newPositionBorrowedAmount = borrowTwo
            .mulUp(
                borrowOne +
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p) -
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p).mul(interestFeesRate)
            )
            .divUp(totalAvailableAmount);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        withdrawalFeesTwo = (borrowOne +
            accrualsForDown(borrowOne, loanDuration - timeDelta, _5p) -
            accrualsForDown(borrowOne, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
            newPositionBorrowedAmount).mul(withdrawalFeesRate);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: borrowOne +
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p) -
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p).mul(interestFeesRate) -
                    newPositionBorrowedAmount -
                    withdrawalFeesTwo,
                expectedWithdrawalFees: withdrawalFeesTwo,
                entries: entries
            });
        }

        {
            uint256 expectedFirstYieldFactor = RAY +
                (accrualsForDown(minDepositAmount, loanDuration, _5p) -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate)).divDown(
                        minDepositAmount,
                        RAY
                    );
            uint256 expectedAdjustedDeposits = minDepositAmount +
                (borrowOne +
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p) -
                    accrualsForDown(borrowOne, loanDuration - timeDelta, _5p).mul(interestFeesRate)).divUp(
                        expectedFirstYieldFactor,
                        RAY
                    );
            uint256 expectedSecondYieldFactor = expectedFirstYieldFactor +
                accrualsForDown(borrowTwo, loanDuration, _5p).divDown(expectedAdjustedDeposits, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: expectedSecondYieldFactor,
                    loanStartEpochId: 2,
                    currentEpochId: 3,
                    latestLoanId: 2,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: minDepositAmount,
                        borrowed: borrowTwo - newPositionBorrowedAmount,
                        available: minDepositAmount +
                            accrualsForDown(minDepositAmount, loanDuration, _5p) -
                            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) -
                            borrowTwo
                                .mulUp(
                                    minDepositAmount +
                                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate)
                                )
                                .divUp(totalAvailableAmount),
                        adjustedOptedOut: 0
                    }),
                    newEpochsAmounts: DataTypes.NewEpochsAmounts({
                        positionsCount: 0,
                        toBeAdjusted: 0,
                        borrowed: 0,
                        available: 0,
                        optedOut: 0,
                        reconfigured: 0
                    }),
                    detachedAmounts: DataTypes.TickDetachedAmounts({
                        positionsCount: 1,
                        toBeAdjusted: newPositionBorrowedAmount +
                            accrualsForDown(newPositionBorrowedAmount, loanDuration, _5p),
                        borrowed: newPositionBorrowedAmount
                    }),
                    optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
                }),
                rate: _5p
            });
        }
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: newPositionBorrowedAmount,
                    expectedAccruals: accrualsForDown(newPositionBorrowedAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: newPositionBorrowedAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: newPositionBorrowedAmount
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: newPositionBorrowedAmount +
                accrualsForDown(newPositionBorrowedAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: newPositionBorrowedAmount
        });
        borrowFees = (borrowOne + borrowTwo + minDepositAmount).mul(borrowingFeesRate);
        interestFees =
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowOne, loanDuration - timeDelta, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFeesOne + withdrawalFeesTwo + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOptedOutNewEpochSinglePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFeesOne = (depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount,
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
                })
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        skip(loanDuration - 2 * timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                        minDepositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        (accrualsForDown(minDepositAmount, loanDuration, _5p)).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        withdrawalFeesTwo = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate)).mul(withdrawalFeesRate);
        interestFees =
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate);
        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFeesOne + withdrawalFeesTwo + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachOptedOutNewEpochMultiplePosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, 2 * depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFeesOne = (depositAmount - borrowAmount / 2).mul(withdrawalFeesRate);

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount / 2 - withdrawalFeesOne,
            expectedWithdrawalFees: withdrawalFeesOne,
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount + minDepositAmount,
            expectedTotalToBeRepaid: borrowAmount +
                minDepositAmount +
                accrualsForDown(minDepositAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: borrowAmount / 2,
                    available: depositAmount - borrowAmount / 2,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    endOfLoanValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                })
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });
        skip(loanDuration - 2 * timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount / 2
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                        minDepositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        uint256(
                            depositAmount +
                                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate)
                        ).div(
                                RAY +
                                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                                        minDepositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                        (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                            accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)).mul(interestFeesRate),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 1,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount /
                2 +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 0,
                rate: 0,
                epochId: 0,
                creationTimestamp: 0,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        withdrawalFeesTwo = (borrowAmount /
            2 +
            accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
            accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p).mul(interestFeesRate)).mul(
                withdrawalFeesRate
            );

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);

        interestFees =
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFeesTwo + withdrawalFeesOne,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testDetachedPositionChangesReferenceLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeIntoLateRepay,
        uint256 partialWithdrawAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 10, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 3, depositAmount / 2);
        timeIntoLateRepay = bound(timeIntoLateRepay, 0, 365 days);
        partialWithdrawAmount = bound(partialWithdrawAmount, minDepositAmount, borrowAmount - minDepositAmount);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.setMinDepositAmount(minDepositAmount / 4);
        vm.prank(lenderOne, lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        // at that point referenceLoan is loan 1 for positionId
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        // when detaching referenceLoan becomes loan 2
        skip(loanDuration + timeIntoLateRepay);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, partialWithdrawAmount);
        // referenceLoan is nulled since partially withdrawing a detached position deposits it back into the current epoch
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: borrowAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                    accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate) -
                    partialWithdrawAmount,
                rate: _5p,
                epochId: 2,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate) -
                partialWithdrawAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, timeIntoLateRepay, lateRepaymentFeeRate).mul(interestFeesRate) -
                partialWithdrawAmount,
            expectedBorrowedAmount: 0
        });
    }
}
