// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';

contract RCLLenderReconfigureTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderReconfigureTest contract');

        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
    }

    function testReconfigureWrongRateRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MIN_RATE.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _1p, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MAX_RATE.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _20p, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_RATE_SPACING.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _5p + _1p / 2, minDepositAmount);
    }

    function testReconfigureSameRateRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_SAME_RATE.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _5p, minDepositAmount);
    }

    function testReconfigureLessThanMinAmountRevert(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 1, minDepositAmount - 1);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);
    }

    function testReconfigureRemainingLessThanMinAmountRevert(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, depositAmount - minDepositAmount + 2, depositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);
    }

    function testReconfigureNotOwnerRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _10p, minDepositAmount);
    }

    function testReconfigureNotBorrowedRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _5p, minDepositAmount);
    }

    function testReconfigureNotLenderRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 3 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);

        vm.prank(governance, governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _10p, minDepositAmount);
    }

    function testWithdrawReconfiguredPositionBeforeRepaymentRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER.selector);
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER.selector);
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);
    }

    function testUpdateRateReconfiguredPositionBeforeRepaymentNotOwnerRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _10p);
    }

    function testUpdateRateReconfiguredPositionBeforeRepaymentWrongRateRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MIN_RATE.selector);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _1p);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MAX_RATE.selector);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _20p);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_RATE_SPACING.selector);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _5p + _1p / 2);
    }

    function testUpdateRateReconfiguredPositionBeforeRepayment() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.expectEmit(true, true, false, true);
        emit RateUpdated(reconfiguredPositionId, _5p, reconfigureAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _5p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: depositAmount - borrowAmount,
                    adjustedOptedOut: depositAmount,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
    }

    function testExitReconfiguredPositionBeforeRepaymentRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER.selector);
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER.selector);
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);
    }

    function testDetachReconfiguredPositionBeforeRepaymentRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.detach(reconfiguredPositionId);
    }

    function testOptOutReconfiguredPositionBeforeRepaymentRevert() public {
        uint256 depositAmount = 4 * minDepositAmount;
        uint256 borrowAmount = 3 * minDepositAmount;
        uint256 reconfigureAmount = 2 * minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_RECONFIGURE_LOAN_NOT_OVER.selector);
        revolvingCreditLineInstance.optOut(reconfiguredPositionId);
    }

    function testReconfigureOptedOutPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 3 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT.selector);
        revolvingCreditLineInstance.reconfigure(positionId, _10p, minDepositAmount);
    }

    function testReconfigureBaseEpochPositionToEmptyTick(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: 0,
                    adjustedOptedOut: depositAmount,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testReconfigureBaseEpochPositionToUnborrowedNotEmptyTick(
        uint256 depositAmount,
        uint256 reconfigureAmount
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: 0,
                    adjustedOptedOut: depositAmount,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount + reconfigureAmount,
                    borrowed: 0,
                    available: depositAmount + reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 2
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testReconfigureBaseEpochPositionToBorrowedTick(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = 2 * depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: depositAmount,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _10p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p) - reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        uint256 yieldFactor = RAY +
            accrualsForDown(depositAmount, loanDuration, _10p).div(depositAmount, RAY) -
            accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate).div(depositAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount + reconfigureAmount.div(yieldFactor, RAY),
                    borrowed: 0,
                    available: depositAmount +
                        reconfigureAmount +
                        accrualsForDown(depositAmount, loanDuration, _10p) -
                        accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate),
                    adjustedOptedOut: 0,
                    positionsCount: 2
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testReconfigureNewEpochPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: depositAmount,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testEarlyRepayReconfigureNewEpochPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount,
        uint256 earlyRepaymentDuration
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        earlyRepaymentDuration = bound(earlyRepaymentDuration, repaymentPeriod + 1, loanDuration - 10);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration - earlyRepaymentDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: depositAmount,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - earlyRepaymentDuration, _5p) -
                reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p)
                        .mul(interestFeesRate)
                        .div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).mul(
                            interestFeesRate
                        ),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testLateRepayReconfiguredNewEpochPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount,
        uint256 lateRepaymentDuration
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        lateRepaymentDuration = bound(lateRepaymentDuration, 1, loanDuration);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        skip(loanDuration + lateRepaymentDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: depositAmount,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) +
                    accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate)
                        .mul(interestFeesRate)
                        .div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                        accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate).mul(
                            interestFeesRate
                        ),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(borrowAmount, lateRepaymentDuration, lateRepaymentFeeRate).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testEarlyRepayBaseEpochReconfiguredPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount,
        uint256 earlyRepaymentDuration
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        earlyRepaymentDuration = bound(earlyRepaymentDuration, repaymentPeriod + 1, loanDuration - 10);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration - earlyRepaymentDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, earlyRepaymentDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p)
                        .mul(interestFeesRate)
                        .div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration - earlyRepaymentDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testLateRepayBaseEpochReconfiguredPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount,
        uint256 lateRepaymentDuration
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        lateRepaymentDuration = bound(lateRepaymentDuration, 1, loanDuration);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration + lateRepaymentDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) +
                    accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate).div(
                        depositAmount,
                        RAY
                    ) -
                    (accrualsForDown(depositAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate))
                        .mul(interestFeesRate)
                        .div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                accrualsForDown(depositAmount, lateRepaymentDuration, lateRepaymentFeeRate).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testReconfigureDetachedPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount / 2 - minDepositAmount);
        uint256 borrowAmount = depositAmount / 2;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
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
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testBorrowAgainReconfiguredAndRemainderOptedOutPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount
    ) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        uint256 yieldFactor = RAY +
            accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY) -
            accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate).div(reconfigureAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount +
                        accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                        accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawAmount.mul(interestFeesRate),
                expectedWithdrawalFees: withdrawAmount.mul(interestFeesRate),
                entries: entries
            });
        }

        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // reconfigured position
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
            positionId: reconfiguredPositionId,
            expectedOwner: address(0)
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });
    }

    function testRolloverReconfiguredAndRemainderOptedOutPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.rollover(borrower, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY) -
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate).div(
                        reconfigureAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount +
                        accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                        accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
    }

    function testOptOutReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(reconfiguredPositionId);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY) -
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate).div(
                        reconfigureAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 2,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
    }

    function testDetachReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;
        uint256 otherBorrowAmount = reconfigureAmount / 2;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, otherBorrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.detach(reconfiguredPositionId);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawalFees = (reconfigureAmount - otherBorrowAmount).mul(interestFeesRate);
            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: reconfiguredPositionId,
                expectedReceivedAmount: reconfigureAmount - otherBorrowAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        uint256 yieldFactor = RAY + accrualsForDown(otherBorrowAmount, loanDuration, _10p).div(reconfigureAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: (otherBorrowAmount +
                        accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                        accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate)).div(
                            yieldFactor,
                            RAY
                        ),
                    borrowed: 0,
                    available: otherBorrowAmount +
                        accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                        accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate),
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: otherBorrowAmount,
                    expectedAccruals: accrualsForDown(otherBorrowAmount, loanDuration, _10p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate);
            uint256 withdrawalFees = withdrawAmount.mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }
    }

    function testDetachAndOptOutReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;
        uint256 otherBorrowAmount = reconfigureAmount / 2;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount / 2);

        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(reconfiguredPositionId);
        revolvingCreditLineInstance.optOut(reconfiguredPositionId);
        vm.stopPrank();

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        uint256 yieldFactor = RAY + accrualsForDown(otherBorrowAmount, loanDuration, _10p).div(reconfigureAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 2,
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: otherBorrowAmount,
                    expectedAccruals: accrualsForDown(otherBorrowAmount, loanDuration, _10p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = otherBorrowAmount +
                accrualsForDown(otherBorrowAmount, loanDuration, _10p) -
                accrualsForDown(otherBorrowAmount, loanDuration, _10p).mul(interestFeesRate);
            uint256 withdrawalFees = withdrawAmount.mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }
    }

    function testPartialWithdrawReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount + 2, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, minDepositAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertWithdrawnEventApprox({
                eventIndex: 4,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: minDepositAmount,
                expectedReceivedAmount: minDepositAmount - minDepositAmount.mul(interestFeesRate),
                expectedWithdrawalFees: minDepositAmount.mul(interestFeesRate),
                entries: entries
            });
        }

        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount - minDepositAmount,
                    borrowed: 0,
                    available: reconfigureAmount - minDepositAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount - minDepositAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount - minDepositAmount,
            expectedUnborrowedAmount: reconfigureAmount - minDepositAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testFullWithdrawReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: reconfigureAmount - reconfigureAmount.mul(interestFeesRate),
                expectedWithdrawalFees: reconfigureAmount.mul(interestFeesRate),
                entries: entries
            });
        }

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // reconfigured position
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
            positionId: reconfiguredPositionId,
            expectedOwner: address(0)
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });
    }

    function testReconfigureAgainReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 otherreconfiguredPositionId = revolvingCreditLineInstance.reconfigure(
            reconfiguredPositionId,
            _5p,
            reconfigureAmount - minDepositAmount
        );

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // origin tick
        uint256 yieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: (reconfigureAmount - minDepositAmount).div(yieldFactor, RAY),
                    borrowed: 0,
                    available: reconfigureAmount - minDepositAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY) -
                    accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate).div(
                        reconfigureAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount - minDepositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1 + loanDuration,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 3, reconfiguredAmount: 0})
            }),
            positionId: otherreconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: otherreconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount - minDepositAmount,
            expectedUnborrowedAmount: reconfigureAmount - minDepositAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = minDepositAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate);
            uint256 withdrawFees = withdrawAmount.mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawFees,
                expectedWithdrawalFees: withdrawFees,
                entries: entries
            });
        }

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(otherreconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = reconfigureAmount - minDepositAmount;
            uint256 withdrawFees = withdrawAmount.mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: otherreconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawFees,
                expectedWithdrawalFees: withdrawFees,
                entries: entries
            });
        }
    }

    function testFurtherBorrowReconfigureBaseEpochPositionToEmptyTick(
        uint256 depositAmount,
        uint256 reconfigureAmount
    ) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount / 2 - minDepositAmount);
        uint256 borrowAmount = depositAmount / 2;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(loanDuration);

        // assert state before repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 2 * borrowAmount,
                    available: 0,
                    adjustedOptedOut: depositAmount,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                reconfigureAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(2 * borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                accrualsForDown(2 * borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                accrualsForDown(2 * borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testPartialExitReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 buyingPositionId = revolvingCreditLineInstance.deposit(_10p, reconfigureAmount, lenderOne);

        skip(loanDuration / 2);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(reconfiguredPositionId, reconfigureAmount / 2);

        uint256 realizedAccruals = accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _10p);

        uint256 expectedBorrowedAmount = (reconfigureAmount /
            2 +
            accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration / 2, _10p),
                RAY
            );

        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount / 2,
                    borrowed: reconfigureAmount / 2,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: reconfigureAmount +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration / 2, _10p),
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
                    optedOut: 0,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount / 2,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 1, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount /
                2 +
                accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _10p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: reconfigureAmount / 2
        });
        // buying position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 1,
                creationTimestamp: loanDuration + 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: buyingPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: buyingPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });
    }

    function testFullExitReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 buyingPositionId = revolvingCreditLineInstance.deposit(_10p, 2 * reconfigureAmount, lenderOne);

        skip(loanDuration / 2);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(reconfiguredPositionId, type(uint256).max);

        uint256 realizedAccruals = accrualsForDown(reconfigureAmount, loanDuration / 2, _10p);

        uint256 expectedBorrowedAmount = (reconfigureAmount +
            accrualsForDown(reconfigureAmount, loanDuration / 2, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration / 2, _10p),
                RAY
            );

        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(reconfigureAmount, loanDuration, _10p).div(reconfigureAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 2,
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
                    toBeAdjusted: 2 *
                        reconfigureAmount +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration / 2, _10p),
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: 2 * reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
                    optedOut: 0,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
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
            positionId: reconfiguredPositionId,
            expectedOwner: address(0)
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });
        // buying position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: 2 * reconfigureAmount,
                rate: _10p,
                epochId: 1,
                creationTimestamp: loanDuration + 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: buyingPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: buyingPositionId,
            expectedCurrentValue: 2 * reconfigureAmount,
            expectedUnborrowedAmount: 2 * reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });
    }

    function testPartialExitToReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 8 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 4 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        uint256 exitPositionId = revolvingCreditLineInstance.deposit(_5p, reconfigureAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        skip(loanDuration / 2);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(exitPositionId, reconfigureAmount / 2);

        uint256 realizedAccruals = accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _5p);

        uint256 expectedBorrowedAmount = (reconfigureAmount /
            2 +
            accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration / 2, _10p),
                RAY
            );

        // origin tick
        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 adjustedAmount = reconfigureAmount.div(yieldFactorFirstLoan, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(reconfigureAmount, loanDuration, _5p).div(adjustedAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: adjustedAmount / 2,
                    borrowed: reconfigureAmount / 2,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration / 2, _10p).div(
                        reconfigureAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 1, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });
        // exiting position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount / 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: loanDuration + 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: exitPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: exitPositionId,
            expectedCurrentValue: reconfigureAmount / 2 + accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: reconfigureAmount / 2
        });
    }

    function testFullExitToReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.reconfigure(0, _10p, reconfigureAmount); // positionId = 0

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, reconfigureAmount / 2, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount / 2);

        skip(loanDuration / 2);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(2, type(uint256).max); // exitPositionId = 2

        uint256 realizedAccruals = accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _5p);

        uint256 expectedBorrowedAmount = (reconfigureAmount /
            2 +
            accrualsForDown(reconfigureAmount / 2, loanDuration / 2, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration / 2, _10p),
                RAY
            );

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);

        uint256 adjustedAmount = (reconfigureAmount / 2).div(yieldFactorFirstLoan, RAY);

        uint256 yieldFactorSecondLoan = yieldFactorFirstLoan +
            accrualsForDown(reconfigureAmount / 2, loanDuration, _5p).div(adjustedAmount, RAY);
        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorSecondLoan,
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration / 2, _10p).div(
                        reconfigureAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 1,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });
        // buying position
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
            positionId: 2,
            expectedOwner: address(0)
        });
        assertPositionGetters({
            positionId: 2,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });
    }

    function testUpdateRateReconfiguredPosition(uint256 depositAmount, uint256 reconfigureAmount) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.updateRate(reconfiguredPositionId, _5p);

        // destination tick
        uint256 yieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount.div(yieldFactor, RAY),
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testBorrowReconfiguredOnPastBorrowedTickWithNewEpoch(
        uint256 depositAmount,
        uint256 reconfigureAmount
    ) public {
        depositAmount = bound(depositAmount, 4 * minDepositAmount, maxBorrowableAmount / 3);
        reconfigureAmount = bound(reconfigureAmount, 2 * minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = 2 * depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        // the additional deposit is to force the second loan start epoch id to be different than 0
        // to test the second branch of reconfigured positions get epoch id util
        uint256 toBeWithdrawnPositionId = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // position is withdrawn to allow for clean test amounts
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(toBeWithdrawnPositionId, type(uint256).max);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, reconfigureAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        skip(loanDuration);

        // origin tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        uint256 firstYieldFactor = RAY +
            accrualsForDown(depositAmount, loanDuration, _10p).div(depositAmount, RAY) -
            accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate).div(depositAmount, RAY);

        uint256 adjustedDeposits = reconfigureAmount.div(firstYieldFactor, RAY);
        uint256 secondYieldFactor = firstYieldFactor +
            accrualsForDown(reconfigureAmount, loanDuration, _10p).div(adjustedDeposits, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: secondYieldFactor,
                loanStartEpochId: 1,
                currentEpochId: 3,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: adjustedDeposits,
                    borrowed: reconfigureAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration, _10p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate) -
                reconfigureAmount,
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount + accrualsForDown(reconfigureAmount, loanDuration, _10p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: reconfigureAmount
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(reconfiguredPositionId, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawAmount = reconfigureAmount +
                accrualsForDown(reconfigureAmount, loanDuration, _10p) -
                accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: reconfiguredPositionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawAmount - withdrawAmount.mul(interestFeesRate),
                expectedWithdrawalFees: withdrawAmount.mul(interestFeesRate),
                entries: entries
            });
        }

        uint256 thirdYieldFactor = secondYieldFactor -
            accrualsForDown(reconfigureAmount, loanDuration, _10p).mul(interestFeesRate).div(adjustedDeposits, RAY);
        uint256 availableAmount = depositAmount +
            accrualsForDown(depositAmount, loanDuration, _10p) -
            accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate);
        adjustedDeposits = availableAmount.div(thirdYieldFactor, RAY);

        // destination tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: thirdYieldFactor,
                loanStartEpochId: 1,
                currentEpochId: 3,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: adjustedDeposits,
                    borrowed: 0,
                    available: availableAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // reconfigured position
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
            positionId: reconfiguredPositionId,
            expectedOwner: address(0)
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });
    }

    function testDetachRemainderPosition(uint256 depositAmount, uint256 reconfigureAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 3 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        uint256 borrowAmount = depositAmount - minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.detach(positionId);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawFees = minDepositAmount.mul(withdrawalFeesRate);
            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: minDepositAmount - withdrawFees,
                expectedWithdrawalFees: withdrawFees,
                entries: entries
            });
        }

        skip(timeDelta);

        // assert state before repayment
        // origin tick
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount,
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
                })
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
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
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount - reconfigureAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        skip(loanDuration - timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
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
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount -
                reconfigureAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount -
                reconfigureAmount -
                minDepositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testLateRepayDetachedRemainderPosition(
        uint256 depositAmount,
        uint256 reconfigureAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 3 * minDepositAmount, maxBorrowableAmount);
        reconfigureAmount = bound(reconfigureAmount, minDepositAmount, depositAmount - 2 * minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);
        uint256 borrowAmount = depositAmount - minDepositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        uint256 reconfiguredPositionId = revolvingCreditLineInstance.reconfigure(positionId, _10p, reconfigureAmount);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertReconfiguredEvent({
                eventIndex: 1,
                expectedPositionId: positionId,
                expectedNewPositionId: reconfiguredPositionId,
                expectedReceiver: lenderOne,
                expectedAmount: reconfigureAmount,
                expectedRate: _10p,
                entries: entries
            });
        }

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.detach(positionId);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 withdrawFees = minDepositAmount.mul(withdrawalFeesRate);
            assertDetachEventApprox({
                eventIndex: 4,
                expectedPositionId: positionId,
                expectedReceivedAmount: minDepositAmount - withdrawFees,
                expectedWithdrawalFees: withdrawFees,
                entries: entries
            });
        }

        skip(loanDuration + timeDelta);

        // assert state before repayment
        // origin tick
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({
                    borrowed: borrowAmount,
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
                })
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 1,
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
                    reconfigured: reconfigureAmount
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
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
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount -
                reconfigureAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // assert state after repayment
        // origin tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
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
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        // destination tick
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: reconfigureAmount,
                    borrowed: 0,
                    available: reconfigureAmount,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: 0,
                    borrowed: 0,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        // remaining position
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
                reconfigured: DataTypes.PositionReconfiguredData({
                    depositLoanId: 0,
                    reconfiguredAmount: reconfigureAmount
                })
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount -
                reconfigureAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate).mulUp(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount -
                reconfigureAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate) -
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        // reconfigured position
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: reconfigureAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 2, reconfiguredAmount: 0})
            }),
            positionId: reconfiguredPositionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: reconfiguredPositionId,
            expectedCurrentValue: reconfigureAmount,
            expectedUnborrowedAmount: reconfigureAmount,
            expectedBorrowedAmount: 0
        });
    }
}
