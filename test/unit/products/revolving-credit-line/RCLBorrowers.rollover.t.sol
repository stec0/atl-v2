// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';

contract RCLBorrowerRolloverTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 expectedInterestFees;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLBorrowerRolloverTest contract');

        vm.mockCall(
            address(revolvingCreditLineInstance),
            abi.encodeWithSelector(IPool.CUSTODIAN.selector),
            abi.encode(revolvingCreditLineInstance.CUSTODIAN())
        );

        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleRolloverEnabled();
    }

    function testRolloverUnauthorizedBorrowerRevert() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_BORROWER.selector);
        revolvingCreditLineInstance.rollover(borrower, ONE);
    }

    function testRolloverPoolPhaseNotOpenRevert() public {
        vm.prank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        setPhase(DataTypes.PoolPhase.CLOSED);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.rollover(borrower, ONE);
    }

    function testRolloverNotActiveRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        vm.stopPrank();

        vm.prank(borrower, borrower);

        vm.expectRevert(RevolvingCreditLineErrors.RCL_ROLLOVER_NOT_ACTIVE.selector);
        revolvingCreditLineInstance.rollover(borrower, ONE);
    }

    function testLateRepaymentRolloverRevert(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, loanDuration + 1, 2 * loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_LATE_ROLLOVER.selector);
        revolvingCreditLineInstance.rollover(borrower, borrowAmount);
    }

    function testRolloverIncreasedBorrow(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);
        newBorrowAmount = bound(
            newBorrowAmount,
            (borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)).div(ONE - borrowingFeesRate) + 10,
            depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                depositAmount -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)
        );

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, newBorrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(
            newBorrowAmount - newBorrowAmount.mulUp(borrowingFeesRate),
            newBorrowAmount.mulUp(borrowingFeesRate),
            borrower
        );
        vm.recordLogs();

        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertERC20Transfer({
            eventIndex: 6,
            from: custodian,
            to: rclAddress,
            expectedAmount: newBorrowAmount -
                (borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)) +
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 8,
            from: rclAddress,
            to: borrower,
            expectedAmount: newBorrowAmount -
                newBorrowAmount.mulUp(borrowingFeesRate) -
                (borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)),
            entries: entries
        });

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
                depositAmount,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedInterestFees: accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: newBorrowAmount,
            expectedTotalToBeRepaid: newBorrowAmount + accrualsForUp(newBorrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 addedAdjustedDeposits = depositAmount.divDown(yieldFactorFirstLoan, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(
                        depositAmount + addedAdjustedDeposits,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount + addedAdjustedDeposits,
                    borrowed: newBorrowAmount,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        newBorrowAmount -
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
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertFees({
            expectedTotalfeesInPool: (borrowAmount + newBorrowAmount).mul(borrowingFeesRate) +
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRolloverDecreasedBorrow(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);
        newBorrowAmount = bound(
            newBorrowAmount,
            minDepositAmount,
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)).div((ONE - borrowingFeesRate)) - 1
        );
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, newBorrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(
            newBorrowAmount - newBorrowAmount.mulUp(borrowingFeesRate),
            newBorrowAmount.mulUp(borrowingFeesRate),
            borrower
        );
        vm.recordLogs();

        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                depositAmount -
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedInterestFees: accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate),
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: newBorrowAmount,
            expectedTotalToBeRepaid: newBorrowAmount + accrualsForUp(newBorrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 addedAdjustedDeposits = depositAmount.divDown(yieldFactorFirstLoan, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(
                        depositAmount + addedAdjustedDeposits,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount + addedAdjustedDeposits,
                    borrowed: newBorrowAmount,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        newBorrowAmount -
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
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertFees({
            expectedTotalfeesInPool: (borrowAmount + newBorrowAmount).mul(borrowingFeesRate) +
                accrualsForUp(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRolloverIncreasedBorrow(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, repaymentPeriod, loanDuration - repaymentPeriod - 1);

        newBorrowAmount = bound(
            newBorrowAmount,
            (borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p)).div(ONE - borrowingFeesRate) + 10,
            depositAmount +
                accrualsForDown(borrowAmount, timeDelta, _5p) +
                depositAmount -
                accrualsForDown(borrowAmount, timeDelta, _5p).mul(interestFeesRate)
        );

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, newBorrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(
            newBorrowAmount - newBorrowAmount.mulUp(borrowingFeesRate),
            newBorrowAmount.mulUp(borrowingFeesRate),
            borrower
        );
        vm.recordLogs();

        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertERC20Transfer({
            eventIndex: 6,
            from: custodian,
            to: rclAddress,
            expectedAmount: newBorrowAmount -
                (borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p)) +
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 8,
            from: rclAddress,
            to: borrower,
            expectedAmount: newBorrowAmount -
                newBorrowAmount.mulUp(borrowingFeesRate) -
                (borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p)),
            entries: entries
        });

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, timeDelta, _5p) -
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate) +
                depositAmount,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, timeDelta, _5p) -
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            expectedInterestFees: accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: newBorrowAmount,
            expectedTotalToBeRepaid: newBorrowAmount + accrualsForUp(newBorrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, timeDelta, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 addedAdjustedDeposits = depositAmount.divDown(yieldFactorFirstLoan, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(
                        depositAmount + addedAdjustedDeposits,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount + addedAdjustedDeposits,
                    borrowed: newBorrowAmount,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, timeDelta, _5p) -
                        newBorrowAmount -
                        accrualsForDown(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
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
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertFees({
            expectedTotalfeesInPool: (borrowAmount + newBorrowAmount).mul(borrowingFeesRate) +
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRolloverDecreasedBorrow(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, repaymentPeriod, loanDuration - repaymentPeriod - 1);

        newBorrowAmount = bound(
            newBorrowAmount,
            minDepositAmount,
            (borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p)).div((ONE - borrowingFeesRate)) - 1
        );

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, newBorrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(
            newBorrowAmount - newBorrowAmount.mulUp(borrowingFeesRate),
            newBorrowAmount.mulUp(borrowingFeesRate),
            borrower
        );
        vm.recordLogs();

        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, timeDelta, _5p) +
                depositAmount -
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, timeDelta, _5p) -
                accrualsForUp(borrowAmount, timeDelta, _5p).mulUp(interestFeesRate),
            expectedInterestFees: accrualsForUp(borrowAmount, timeDelta, _5p).mulUp(interestFeesRate),
            entries: entries
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: newBorrowAmount,
            expectedTotalToBeRepaid: newBorrowAmount + accrualsForUp(newBorrowAmount, loanDuration, _5p)
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).div(depositAmount, RAY) -
            accrualsForDown(borrowAmount, timeDelta, _5p).mul(interestFeesRate).div(depositAmount, RAY);
        uint256 addedAdjustedDeposits = depositAmount.divDown(yieldFactorFirstLoan, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(
                        depositAmount + addedAdjustedDeposits,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount + addedAdjustedDeposits,
                    borrowed: newBorrowAmount,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, timeDelta, _5p) -
                        newBorrowAmount -
                        accrualsForDown(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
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
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertFees({
            expectedTotalfeesInPool: (borrowAmount + newBorrowAmount).mul(borrowingFeesRate) +
                accrualsForUp(borrowAmount, timeDelta, _5p).mul(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
