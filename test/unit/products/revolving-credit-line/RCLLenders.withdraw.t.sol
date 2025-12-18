// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderWithdrawTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 positionOne;
    uint256 positionTwo;
    uint256 positionThree;
    uint256 withdrawalFees;
    uint256 secondWithdrawalFees;
    uint256 positionOneValue;
    uint256 interestFees;
    uint256 borrowFees;
    uint256 detachFees;
    uint256 interestFeesBaseEpoch;
    uint256 interestFeesNewEpoch;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderWithdrawTest contract');
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
    }

    function testWithdrawNotOwnerRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.startPrank(governance, governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        rolesManager.grantRole(LENDER_ALLOWER_ROLE, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(LENDER_ROLE, uniquePoolIdentifier)), lenderOne);
        vm.stopPrank();

        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.withdraw(0, type(uint256).max);
    }

    function testWithdrawUnauthorizedLenderRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_FORCE_WITHDRAW_ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.withdraw(0, type(uint256).max);
    }

    function testWithdrawFreezePeriodRevert(uint256 freezePeriod) public {
        freezePeriod = bound(freezePeriod, loanDuration / 2, loanDuration - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.setFreezePeriod(freezePeriod);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);
        skip(loanDuration - freezePeriod + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_LOAN_IN_ROLLOVER_PERIOD.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawPoolPhaseDefaultRevert() public {
        setPhase(DataTypes.PoolPhase.NON_STANDARD);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.withdraw(0, type(uint256).max);
    }

    function testWithdrawOfNotOwnedPositionRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawOfNotExistingPositionRevert() public {
        vm.expectRevert('NOT_MINTED');
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(5, type(uint256).max);
    }

    function testWithdrawTimelockedRevert() public {
        vm.startPrank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_TIMELOCK.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawBaseEpochBorrowedPositionDuringLoanRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        skip(1);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawNewEpochBorrowedPositionDuringLoanRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawFreezePeriodRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.setFreezePeriod(loanDuration / 2);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip((3 * loanDuration) / 4);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_LOAN_IN_ROLLOVER_PERIOD.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawBaseEpochOptedOutPositionDuringAssociatedLoanRevert(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testNonStandardProcedureStartedWithdrawSuccess(uint256 timelock) public {
        timelock = bound(timelock, 10 days, 365 days);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        vm.stopPrank();
        skip(timelock - 1);
        // Withdraw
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
    }

    function testNonStandardPhaseWithdrawRevert(uint256 timelock) public {
        timelock = bound(timelock, 10 days, 365 days);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, timelock);
        skip(timelock);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();
        // Borrow
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testDepositWithdrawNoBorrowBaseEpoch(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = depositAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: depositAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 1,
            from: custodian,
            to: rclAddress,
            expectedAmount: depositAmount,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 3,
            from: rclAddress,
            to: lenderOne,
            expectedAmount: depositAmount - withdrawalFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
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

        assertFees({
            expectedTotalfeesInPool: withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawOfBaseEpochRepaidPosition(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        uint256 expectedWithdrawnAmount = depositAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            interestFees;

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.withdraw(
            positionId,
            type(uint256).max
        );

        withdrawalFees = expectedWithdrawnAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: expectedWithdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            expectedWithdrawnAmount - withdrawalFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, withdrawalFees, 100, 'returned fees error');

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
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
                    interestFees.divDown(depositAmount, RAY),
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
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawOfBorrowedRepaidNewEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration - 1);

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
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        interestFees =
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate);

        uint256 expectedWithdrawnAmount = depositAmount +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.withdraw(
            positionId,
            type(uint256).max
        );

        withdrawalFees = expectedWithdrawnAmount.mulUp(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: expectedWithdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            expectedWithdrawnAmount - withdrawalFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, withdrawalFees, 100, 'returned fees error');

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
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate),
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawAfterFullLoanCycleOfBaseEpochPositionDepositedDuringLoan(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 expectedEndOfLoanOneTickYieldFactor = RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(minDepositAmount, RAY);

        uint256 expectedEndOfLoanTwoTickYieldFactor = expectedEndOfLoanOneTickYieldFactor +
            (accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).divDown(
                    minDepositAmount + depositAmount.divUp(expectedEndOfLoanOneTickYieldFactor, RAY),
                    RAY
                );

        uint256 expectedWithdrawnAmount = depositAmount +
            (accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).mulUp(depositAmount).divUp(
                    depositAmount +
                        minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate)
                );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFees = expectedWithdrawnAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: expectedWithdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedEndOfLoanTwoTickYieldFactor,
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: 0,
                    available: minDepositAmount.mul(expectedEndOfLoanTwoTickYieldFactor, RAY),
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        interestFees =
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + interestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawNewEpochNotBorrowedDuringLoan(uint256 timeDelta, uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        timeDelta = bound(timeDelta, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        skip(timeDelta);
        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFees = depositAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: depositAmount - withdrawalFees,
            expectedWithdrawalFees: depositAmount.mulUp(withdrawalFeesRate),
            entries: entries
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
                currentEpochId: 1,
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount,
            expectedTotalToBeRepaid: minDepositAmount + accrualsForDown(minDepositAmount, loanDuration, _5p)
        });

        borrowFees = minDepositAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawBaseEpochOtherTickNotBorrowedDuringLoan(uint256 depositAmount, uint256 timeDelta) public {
        timeDelta = bound(timeDelta, 1, loanDuration);
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        skip(timeDelta);
        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        withdrawalFees = depositAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: depositAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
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
                currentEpochId: 1,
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
            rate: _10p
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
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount,
            expectedTotalToBeRepaid: minDepositAmount + accrualsForDown(minDepositAmount, loanDuration, _5p)
        });

        borrowFees = minDepositAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawBaseEpochOptedOutPositionAfterRepayOfOptedOutLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        interestFees = accrualsForDown(borrowAmount, _5p, loanDuration).mul(interestFeesRate);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        uint256 withdrawnAmount = depositAmount + accrualsForDown(borrowAmount, _5p, loanDuration) - interestFees;

        withdrawalFees = withdrawnAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedTickYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            interestFees.div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedTickYieldFactor,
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
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        borrowFees = borrowAmount.mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawBaseEpochOptedOutPositionAfterOtherLoanEnds(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        uint256 withdrawnAmount = depositAmount +
            depositAmount
                .mulDown(
                    accrualsForDown(borrowAmount, _5p, loanDuration) -
                        accrualsForDown(borrowAmount, _5p, loanDuration).mul(interestFeesRate)
                )
                .divDown(depositAmount + minDepositAmount);
        withdrawalFees = withdrawnAmount.mulUp(withdrawalFeesRate);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: positionId,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: withdrawnAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }
        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedTickYieldFactor = RAY +
            (accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).div(
                    depositAmount + minDepositAmount,
                    RAY
                ) +
            (accrualsForDown(minDepositAmount, loanDuration, _5p) -
                accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate)).div(minDepositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedTickYieldFactor,
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
                        minDepositAmount
                            .mulDown(
                                accrualsForDown(borrowAmount, _5p, loanDuration) -
                                    accrualsForDown(borrowAmount, _5p, loanDuration).mul(interestFeesRate)
                            )
                            .divDown(depositAmount + minDepositAmount),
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);

        interestFees = accrualsForDown(minDepositAmount + borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawNewEpochOptedOutPositionDuringAssociatedLoanFail(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration - timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
    }

    function testWithdrawNewEpochOptedOutPositionAfterAssociatedLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        uint256 withdrawnAmount = depositAmount +
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta) -
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta).mul(interestFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = withdrawnAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedTickYieldFactor = RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(minDepositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedTickYieldFactor,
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
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate),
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        interestFees =
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawNewEpochOptedOutPositionAfterOtherLoanEnds(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 1, loanDuration);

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
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        uint256 withdrawnAmount = depositAmount +
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta) -
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta).mul(interestFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = withdrawnAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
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
                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) +
                    accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
                    (accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        accrualsForDown(minDepositAmount, loanDuration, _5p)).mul(interestFeesRate).div(
                            minDepositAmount,
                            RAY
                        ),
                loanStartEpochId: 2,
                currentEpochId: 3,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: minDepositAmount,
                    borrowed: 0,
                    available: minDepositAmount +
                        accrualsForDown(minDepositAmount, 2 * loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, 2 * loanDuration, _5p).mul(interestFeesRate),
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
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: address(0)
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        borrowFees = (borrowAmount + 2 * minDepositAmount).mul(borrowingFeesRate);

        interestFees =
            accrualsForDown(2 * minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, _5p, loanDuration - timeDelta).mul(interestFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawDoubleExitBaseEpochSameTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 4);
        timeDelta = bound(timeDelta, 10, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionThree = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionOne, type(uint256).max);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionTwo, type(uint256).max);
        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        /// @dev deposit dust due to imprecision
        token.mint(governance, getToleratedImprecision());
        vm.startPrank(governance, governance);
        token.approve(custodian, getToleratedImprecision());
        revolvingCreditLineInstance.CUSTODIAN().exceptionalDeposit(getToleratedImprecision());
        vm.stopPrank();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionThree, type(uint256).max);

        uint256 accrualsToExitPosition = accrualsForDown(borrowAmount / 3, timeDelta, _5p);
        uint256 withdrawnAmount = depositAmount +
            accrualsForDown(borrowAmount / 3, loanDuration, _5p) -
            accrualsForDown(borrowAmount / 3, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown((2 * borrowAmount) / 3 + 2 * accrualsToExitPosition, loanDuration - timeDelta, _5p) -
            accrualsForDown((2 * borrowAmount) / 3 + 2 * accrualsToExitPosition, loanDuration - timeDelta, _5p).mul(
                interestFeesRate
            );

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionThree,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawnAmount - withdrawnAmount.mulUp(withdrawalFeesRate),
            expectedWithdrawalFees: withdrawnAmount.mulUp(withdrawalFeesRate),
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(3 * depositAmount, RAY) +
            (accrualsForDown(borrowAmount / 3 + accrualsToExitPosition, loanDuration - timeDelta, _5p)).divDown(
                2 * depositAmount,
                RAY
            ) +
            (
                accrualsForDown(
                    borrowAmount / 3 + accrualsToExitPosition + (borrowAmount / 3 + accrualsToExitPosition) / 2,
                    loanDuration - timeDelta,
                    _5p
                )
            ).divDown(depositAmount, RAY) -
            accrualsForDown(borrowAmount / 3, loanDuration, _5p).mul(interestFeesRate).divDown(depositAmount, RAY) -
            accrualsForDown((borrowAmount / 3 + accrualsToExitPosition) / 2, loanDuration - timeDelta, _5p)
                .mul(interestFeesRate)
                .divDown(depositAmount, RAY) -
            accrualsForDown(
                borrowAmount / 3 + accrualsToExitPosition + (borrowAmount / 3 + accrualsToExitPosition) / 2,
                loanDuration - timeDelta,
                _5p
            ).mul(interestFeesRate).divDown(depositAmount, RAY);

        /// @dev multi cycle tick asssertion used here because exit have same effect
        assertTickStateMultiCycle({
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
            positionId: positionOne,
            expectedOwner: address(0)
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
            positionId: positionTwo,
            expectedOwner: address(0)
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
            positionId: positionThree,
            expectedOwner: address(0)
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
    }

    function testWithdrawUnborrowedRateUpdatedPosition(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.startPrank(lenderOne, lenderOne);
        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        positionTwo = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.updateRate(positionOne, _10p);
        revolvingCreditLineInstance.updateRate(positionTwo, _9p);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionOne, type(uint256).max);

        uint256 withdrawnAmount = depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - interestFees;

        withdrawalFees = withdrawnAmount.mulUp(withdrawalFeesRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionOne,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawnAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: 1 + 2 * loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    interestFees.div(depositAmount, RAY),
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
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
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
            rate: _6p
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
            rate: _10p
        });
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _9p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: depositAmount - borrowAmount,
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
            rate: _9p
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
            positionId: positionOne,
            expectedOwner: address(0)
        });

        borrowFees = (borrowAmount * 2).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawUnborrowedPositionAfterMaturity() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        positionTwo = revolvingCreditLineInstance.deposit(_15p, 2 * minDepositAmount, lenderOne);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(2 * loanDuration);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionTwo, type(uint256).max);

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
            positionId: positionTwo,
            expectedOwner: address(0)
        });
    }

    function testPartialWithdrawAmountTooLowRevert(uint256 withdrawalAmount) public {
        withdrawalAmount = bound(withdrawalAmount, 1, minDepositAmount - 1);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 5 * minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        skip(1);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.withdraw(positionId, withdrawalAmount);
    }

    function testPartialWithdrawAmountTooHighRevert(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        withdrawAmount = bound(withdrawAmount, depositAmount + 1, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        skip(1);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_HIGH.selector);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);
    }

    function testPartialWithdrawRemainingAmountTooLowRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        skip(2);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.withdraw(positionId, minDepositAmount / 2);
    }

    function testPartialWithdrawNotLenderRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, 2 * minDepositAmount, lenderOne);
        vm.prank(governance, governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_FORCE_WITHDRAW_ONLY_GOVERNANCE.selector);
        revolvingCreditLineInstance.withdraw(positionId, minDepositAmount);
    }

    function testPartialWithdrawNotPositionOwnerRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.withdraw(positionId, minDepositAmount);
    }

    function testPartialWithdrawBorrowedPositionRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.withdraw(positionId, minDepositAmount);
    }

    function testPartialWithdrawBaseEpochPosition(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(1);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionOne,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 0,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: 0,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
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
                    positionsCount: 1,
                    adjustedDeposits: depositAmount - withdrawAmount,
                    borrowed: 0,
                    available: depositAmount - withdrawAmount,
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
                baseDeposit: depositAmount - withdrawAmount,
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
            expectedCurrentValue: depositAmount - withdrawAmount,
            expectedUnborrowedAmount: depositAmount - withdrawAmount,
            expectedBorrowedAmount: 0
        });
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        assertFees({
            expectedTotalfeesInPool: withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialWithdrawNewEpochPosition(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(1);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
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
                currentEpochId: 1,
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
                    toBeAdjusted: depositAmount - withdrawAmount,
                    borrowed: 0,
                    available: depositAmount - withdrawAmount,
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
                baseDeposit: depositAmount - withdrawAmount,
                rate: _5p,
                epochId: 1,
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
            expectedCurrentValue: depositAmount - withdrawAmount,
            expectedUnborrowedAmount: depositAmount - withdrawAmount,
            expectedBorrowedAmount: 0
        });
        borrowFees = minDepositAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialWithdrawBaseEpochPositionAfterRepay(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = withdrawAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        withdrawalFees = withdrawAmount.mul(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);

        uint256 expectedYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            interestFees.div(depositAmount, RAY);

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
                    adjustedDeposits: depositAmount - withdrawAmount.div(expectedYieldFactor, RAY),
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        withdrawAmount -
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
                baseDeposit: depositAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) -
                    interestFees -
                    withdrawAmount,
                rate: _5p,
                epochId: 1,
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
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                withdrawAmount,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                withdrawAmount,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialWithdrawNewEpochPositionAfterRepay(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = withdrawAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedYieldFactor = RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).div(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).div(minDepositAmount, RAY);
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
                    adjustedDeposits: minDepositAmount +
                        depositAmount.div(expectedYieldFactor, RAY) +
                        (accrualsForDown(borrowAmount, loanDuration, _5p) -
                            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).div(
                                expectedYieldFactor,
                                RAY
                            ) -
                        withdrawAmount.div(expectedYieldFactor, RAY),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositAmount +
                        accrualsForDown(minDepositAmount + borrowAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount + borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                        withdrawAmount,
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
                baseDeposit: depositAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) -
                    withdrawAmount,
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
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                withdrawAmount -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                withdrawAmount -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);
        interestFees =
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialWithdrawOptedOutPositionAfterLoanAutomaticFullWithdraw(
        uint256 depositAmount,
        uint256 withdrawAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        uint256 borrowAmount = withdrawAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        uint256 withdrawableAmount = depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - interestFees;

        withdrawalFees = withdrawableAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawableAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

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
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    interestFees.div(depositAmount, RAY),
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
        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialWithdrawDetachedPositionAfterRepayResetDetachedData(
        uint256 depositAmount,
        uint256 withdrawAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, 2 * minDepositAmount, depositAmount - 2 * minDepositAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, borrowAmount - minDepositAmount);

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
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);

        uint256 expectedYieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);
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
                    adjustedDeposits: borrowAmount.div(expectedYieldFactor, RAY) +
                        (accrualsForDown(borrowAmount, loanDuration, _5p) - interestFees).div(
                            expectedYieldFactor,
                            RAY
                        ) -
                        withdrawAmount.div(expectedYieldFactor, RAY),
                    borrowed: 0,
                    available: borrowAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        withdrawAmount -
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
                baseDeposit: borrowAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) -
                    withdrawAmount -
                    interestFees,
                rate: _5p,
                epochId: 1,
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
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                withdrawAmount -
                interestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                withdrawAmount -
                interestFees,
            expectedBorrowedAmount: 0
        });

        detachFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);
        borrowFees = borrowAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + detachFees + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testFullBorrowCycleAfterPositionPartialWithdrawedAfterFullLoanCycle(
        uint256 depositAmount,
        uint256 withdrawAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount - withdrawAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 expectedFirstYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 expectedAdjustedDeposits = depositAmount - withdrawAmount.div(expectedFirstYieldFactor, RAY);
        uint256 expectedSecondYieldFactor = expectedFirstYieldFactor +
            accrualsForDown(depositAmount - withdrawAmount, loanDuration, _5p).div(expectedAdjustedDeposits, RAY) -
            accrualsForDown(depositAmount - withdrawAmount, loanDuration, _5p).mul(interestFeesRate).div(
                expectedAdjustedDeposits,
                RAY
            );

        interestFees = (accrualsForDown(borrowAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount - withdrawAmount, loanDuration, _5p)).mul(interestFeesRate);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedSecondYieldFactor,
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: 0,
                    available: depositAmount -
                        withdrawAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount - withdrawAmount, loanDuration, _5p) -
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
                baseDeposit: depositAmount -
                    withdrawAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        positionOneValue =
            depositAmount -
            withdrawAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount - withdrawAmount, loanDuration, _5p) -
            interestFees;
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: positionOneValue,
            expectedUnborrowedAmount: positionOneValue,
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + depositAmount - withdrawAmount).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawAmount.mulUp(withdrawalFeesRate) + borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowAgainPartialWithdrawBaseEpochPositionAfterRepayMultiplePositions(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        uint256 borrowAmount = 2 * depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        uint256 withdrawAmount = depositAmount /
            2 +
            accrualsForDown(depositAmount, loanDuration, _10p) -
            accrualsForUp(depositAmount, loanDuration, _10p).mulUp(interestFeesRate);

        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.withdraw(1, withdrawAmount);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();
            assertWithdrawnEventApprox({
                eventIndex: 4,
                expectedPositionId: 1,
                expectedAmountToWithdraw: withdrawAmount,
                expectedReceivedAmount: withdrawAmount - withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });
        }
        uint256 expectedYieldFactor = RAY +
            accrualsForDown(2 * depositAmount, loanDuration, _10p).div(2 * depositAmount, RAY) -
            accrualsForDown(2 * depositAmount, loanDuration, _10p).mul(interestFeesRate).div(2 * depositAmount, RAY);

        uint256 expectedAdjustedDeposits = 2 * depositAmount - uint256(withdrawAmount).div(expectedYieldFactor, RAY);
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: 0,
                    available: (3 * depositAmount) /
                        2 +
                        accrualsForDown(depositAmount, loanDuration, _10p) -
                        accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate),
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
            rate: _10p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _10p) -
                accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _10p) -
                accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _10p,
                epochId: 1,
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
            expectedCurrentValue: depositAmount / 2,
            expectedUnborrowedAmount: depositAmount / 2,
            expectedBorrowedAmount: 0
        });

        // @dev this assertion shows that adjusted amounts for the second position do not change
        // this is to validate that the operations modifying the base deposit and epoch of a
        // base epoch position after a partial withdraw does not affect the protocol accounting
        assertApproxEqAbs(
            uint256(depositAmount / 2).div(expectedYieldFactor, RAY),
            depositAmount - uint256(withdrawAmount).div(expectedYieldFactor, RAY),
            getToleratedImprecision(),
            'partially withdrawn adjusted amount error'
        );

        uint256 secondBorrowAmount = (3 * depositAmount) /
            2 +
            accrualsForDown(depositAmount, loanDuration, _10p) -
            accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, secondBorrowAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor +
                    accrualsForDown(secondBorrowAmount, loanDuration, _10p).div(expectedAdjustedDeposits, RAY) -
                    accrualsForDown(secondBorrowAmount, loanDuration, _10p).mul(interestFeesRate).div(
                        expectedAdjustedDeposits,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: expectedAdjustedDeposits,
                    borrowed: 0,
                    available: (3 * depositAmount) /
                        2 +
                        accrualsForDown(depositAmount, loanDuration, _10p) +
                        accrualsForDown(secondBorrowAmount, loanDuration, _10p) -
                        (accrualsForDown(depositAmount, loanDuration, _10p) +
                            accrualsForDown(secondBorrowAmount, loanDuration, _10p)).mul(interestFeesRate),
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
            rate: _10p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 0,
            expectedOwner: lenderOne
        });
        uint256 firstPositionBorrowedSecondLoan = depositAmount +
            accrualsForDown(depositAmount, loanDuration, _10p) -
            accrualsForDown(depositAmount, loanDuration, _10p).mul(interestFeesRate);

        positionOneValue =
            depositAmount +
            accrualsForDown(depositAmount, loanDuration, _10p) +
            accrualsForDown(firstPositionBorrowedSecondLoan, loanDuration, _10p) -
            (accrualsForDown(depositAmount, loanDuration, _10p) +
                accrualsForDown(firstPositionBorrowedSecondLoan, loanDuration, _10p)).mul(interestFeesRate);

        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: positionOneValue,
            expectedUnborrowedAmount: positionOneValue,
            expectedBorrowedAmount: 0
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _10p,
                epochId: 1,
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
            expectedCurrentValue: depositAmount /
                2 +
                accrualsForDown(depositAmount / 2, loanDuration, _10p) -
                accrualsForDown(depositAmount / 2, loanDuration, _10p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount /
                2 +
                accrualsForDown(depositAmount / 2, loanDuration, _10p) -
                accrualsForDown(depositAmount / 2, loanDuration, _10p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
    }

    function testWithdrawEarlyRepayOneTickBorrowManyEpochs(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        skip(timeDelta / 2);
        uint256 positionIdNewEpoch = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta / 2);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

        vm.startPrank(lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(0, type(uint256).max);

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            interestFeesBaseEpoch = accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mul(
                interestFeesRate
            );

            withdrawalFees = (depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                interestFeesBaseEpoch).mul(withdrawalFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: 0,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: depositAmount +
                    accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                    interestFeesBaseEpoch -
                    withdrawalFees,
                expectedWithdrawalFees: withdrawalFees,
                entries: entries
            });

            vm.recordLogs();

            revolvingCreditLineInstance.withdraw(positionIdNewEpoch, type(uint256).max);
            entries = vm.getRecordedLogs();

            interestFeesNewEpoch = accrualsForDown(borrowAmount, timeDelta / 2, _5p).mul(interestFeesRate);

            secondWithdrawalFees = (depositAmount +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                interestFeesNewEpoch).mul(withdrawalFeesRate);
            assertWithdrawnEventApprox({
                eventIndex: 5,
                expectedPositionId: positionIdNewEpoch,
                expectedAmountToWithdraw: type(uint256).max,
                expectedReceivedAmount: depositAmount +
                    accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                    interestFeesNewEpoch -
                    secondWithdrawalFees,
                expectedWithdrawalFees: secondWithdrawalFees,
                entries: entries
            });
        }
        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: borrowAmount,
            expectedAccruals: accrualsForDown(borrowAmount, loanDuration - timeDelta / 2, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });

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
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta / 2 - timeDelta / 2,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 yieldFactor = RAY +
            accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForUp(depositAmount, loanDuration - timeDelta / 2 - timeDelta / 2, _5p).div(depositAmount, RAY) -
            interestFeesBaseEpoch.div(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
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
        borrowFees = (depositAmount + borrowAmount).mul(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: withdrawalFees +
                secondWithdrawalFees +
                borrowFees +
                interestFeesBaseEpoch +
                interestFeesNewEpoch,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawOldOptedOutPositionDuringNextLoanFreezePeriod(
        uint256 freezePeriod,
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        freezePeriod = bound(freezePeriod, loanDuration / 2, loanDuration - 1);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.setFreezePeriod(freezePeriod);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - freezePeriod, loanDuration - 1);

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, 2 * depositAmount, lenderOne);

        skip(loanDuration);

        vm.startPrank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        revolvingCreditLineInstance.borrow(borrower, 2 * depositAmount);
        vm.stopPrank();

        skip(timeDelta);

        vm.prank(lenderOne, lenderOne);
        vm.getRecordedLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        interestFees = accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate);

        uint256 withdrawAmount = (accrualsForDown(depositAmount, loanDuration, _5p) - interestFees + depositAmount);

        withdrawalFees = withdrawAmount.mul(withdrawalFeesRate);

        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        {
            uint256 firstYieldFactor = RAY +
                accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                interestFees.div(depositAmount, RAY);

            uint256 adjustedDeposits = (2 * depositAmount).div(firstYieldFactor, RAY);

            uint256 secondYieldFactor = firstYieldFactor +
                accrualsForDown(2 * depositAmount, loanDuration, _5p).div(adjustedDeposits, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: secondYieldFactor,
                    loanStartEpochId: 1,
                    currentEpochId: 2,
                    latestLoanId: 2,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: adjustedDeposits,
                        borrowed: 2 * depositAmount,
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
        }

        borrowFees = (3 * depositAmount).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testForceWithdrawBaseEpochPositionAfterRepay(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        uint256 borrowAmount = depositAmount;

        vm.startPrank(governance, governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        rolesManager.grantRole(LENDER_ALLOWER_ROLE, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(LENDER_ROLE, uniquePoolIdentifier)), lenderOne);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);

        vm.prank(governance, governance);
        rolesManager.revokeRole(keccak256(abi.encodePacked(LENDER_ROLE, uniquePoolIdentifier)), lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.recordLogs();
        vm.prank(governance, governance);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        uint256 withdrawAmount = depositAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        withdrawalFees = withdrawAmount.mulUp(withdrawalFeesRate);
        assertERC20Transfer({
            eventIndex: 1,
            from: custodian,
            to: rclAddress,
            expectedAmount: withdrawAmount,
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 3,
            from: rclAddress,
            to: lenderOne,
            expectedAmount: withdrawAmount - withdrawalFees,
            entries: entries
        });
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: withdrawAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: 0,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 expectedYieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);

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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: 0,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
                borrowAmount.mul(borrowingFeesRate) +
                withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
