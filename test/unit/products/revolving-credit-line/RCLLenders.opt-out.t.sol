// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderOptOutTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 borrowFees;
    uint256 interestFees;
    uint256 withdrawalFees;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderOptOutTest contract');

        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
    }

    function testOptOutUnauthorizedLenderRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutPoolPhaseNotOpenRevert() public {
        setPhase(DataTypes.PoolPhase.CLOSED);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.optOut(0);
    }

    function testOptOutOfNotOwnedPositionRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutNoLoanRunningRevert() public {
        vm.startPrank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutLoanFreezePeriodRevert(uint256 freezePeriod) public {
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
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutNoLoanRunningOnTickRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_6p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutNoLoanRunningOnEpochRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testHasAlreadyOptOutRevertSameLoan() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testHasAlreadyOptOutRevertNewLoan(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount * 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount * 2);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_HAS_OPTED_OUT.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testOptOutAfterMaturityRevert(uint256 timeDelta) public {
        timeDelta = bound(timeDelta, loanDuration + 1, loanDuration + 365 days);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_MATURITY_PASSED.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testNonStandardPhaseOptOutRevert() public {
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        skip(10 days);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();

        // Borrow
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.optOut(positionId);
    }

    function testNonStandardPhaseDepositRevert() public {
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        skip(10 days);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.updateRate(positionId, _6p);
    }

    function testOptOutPartialBaseEpochPosition(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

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
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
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
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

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
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount - borrowAmount,
            expectedBorrowedAmount: borrowAmount
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
        });
    }

    function testFurtherBorrowedOptedOutBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 1, loanDuration / 2);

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
        skip(timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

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
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
                    accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount * 2,
                    available: depositAmount - 2 * borrowAmount,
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
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount - 2 * borrowAmount,
            expectedBorrowedAmount: 2 * borrowAmount
        });

        skip(timeDelta);
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, timeDelta * 2, _5p) +
                accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount - borrowAmount * 2,
            expectedBorrowedAmount: borrowAmount * 2
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount * 2,
            expectedTotalToBeRepaid: borrowAmount *
                2 +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)
        });
    }

    function testOptOutFullBaseEpochPosition(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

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
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount,
            expectedTotalToBeRepaid: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p)
        });
    }

    function testBaseEpochOptedOutPositionRetainValueAfterSuccessiveLoans(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(loanDuration);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(depositAmount, loanDuration, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount * 2, loanDuration, _5p).divDown(depositAmount * 2, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: depositAmount * 2,
                    available: 0,
                    adjustedOptedOut: depositAmount,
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
            rate: _5p
        });

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertRepaidEventApprox({
                eventIndex: 2,
                expectedRepaidAmount: 2 *
                    depositAmount +
                    accrualsForUp(2 * depositAmount, loanDuration, _5p) -
                    accrualsForUp(2 * depositAmount, loanDuration, _5p).mulUp(interestFeesRate),
                expectedInterestFees: accrualsForUp(2 * depositAmount, loanDuration, _5p).mulUp(interestFeesRate),
                entries: entries
            });
        }

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount * 2, loanDuration, _5p).divDown(depositAmount * 2, RAY) -
                    accrualsForDown(depositAmount * 2, loanDuration, _5p).mul(interestFeesRate).divDown(
                        depositAmount * 2,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForUp(depositAmount, loanDuration, _5p) -
                        accrualsForUp(depositAmount, loanDuration, _5p).mul(interestFeesRate),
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

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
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
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
    }

    function testOptOutFullNewEpoch(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration - timeDelta, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: depositAmount,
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
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        skip(loanDuration - timeDelta);

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: 2 * depositAmount,
            expectedTotalToBeRepaid: 2 *
                depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p)
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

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
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate),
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

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        interestFees = (accrualsForDown(depositAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount, loanDuration - timeDelta, _5p)).mul(interestFeesRate);

        borrowFees = (depositAmount * 2).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOptOutPartialNewEpoch(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount / 2);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 2,
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p),
                    borrowed: depositAmount / 2,
                    available: depositAmount / 2,
                    optedOut: depositAmount / 2,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount / 2,
            expectedUnborrowedAmount: depositAmount / 4,
            expectedBorrowedAmount: depositAmount / 4
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount + depositAmount / 2,
            expectedTotalToBeRepaid: depositAmount +
                depositAmount /
                2 +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p)
        });

        skip(loanDuration - timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount /
                2 +
                accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount /
                2 +
                accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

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
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (depositAmount /
                            2 +
                            accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p) -
                            accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p).mul(interestFeesRate))
                            .divDown(
                                RAY +
                                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                                    accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).div(
                                        depositAmount,
                                        RAY
                                    ),
                                RAY
                            ),
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) +
                        depositAmount /
                        2 +
                        accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p) -
                        (accrualsForDown(depositAmount, loanDuration, _5p) +
                            accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p)).mul(interestFeesRate),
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

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        interestFees = (accrualsForDown(depositAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount / 4, loanDuration - timeDelta, _5p) *
            2).mul(interestFeesRate);

        borrowFees = (depositAmount / 2 + depositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testFurtherBorrowOfOptedOutPartialNewEpochPosition(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, 0, loanDuration / 4);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 2,
                    toBeAdjusted: 2 *
                        depositAmount +
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(depositAmount, loanDuration - 2 * timeDelta, _5p),
                    borrowed: depositAmount * 2,
                    available: 0,
                    optedOut: depositAmount,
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
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(depositAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount * 3,
            expectedTotalToBeRepaid: depositAmount *
                3 +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositAmount, loanDuration - 2 * timeDelta, _5p)
        });

        skip(loanDuration - 2 * timeDelta);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositAmount / 2, loanDuration - 2 * timeDelta, _5p) -
                (accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p) +
                    accrualsForDown(depositAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositAmount / 2, loanDuration - 2 * timeDelta, _5p) -
                (accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p) +
                    accrualsForDown(depositAmount / 2, loanDuration - 2 * timeDelta, _5p)).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        borrowFees = (depositAmount * 3).mulUp(borrowingFeesRate);
        interestFees = (accrualsForDown(depositAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount, loanDuration - 2 * timeDelta, _5p) +
            accrualsForDown(depositAmount, loanDuration - timeDelta, _5p)).mul(interestFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testNewEpochOptedOutPositionRetainValueAfterSuccessiveLoans(
        uint256 depositAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, 0, loanDuration / 4);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount + accrualsForDown(depositAmount, loanDuration - timeDelta, _5p),
                    borrowed: depositAmount,
                    available: 0,
                    optedOut: depositAmount,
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
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        skip(loanDuration - timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (3 * depositAmount).mulUp(borrowingFeesRate);
        interestFees =
            accrualsForUp(depositAmount, loanDuration, _5p).mulDown(interestFeesRate) *
            2 +
            accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate);
        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOptOutOfBaseEpochPositionAfterOneLoanLifeCycleAlreadyHappened(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        skip(loanDuration);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 2);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(loanDuration);

        vm.recordLogs();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 expectedInterestFees = accrualsForUp(depositAmount, loanDuration, _5p).mulDown(interestFeesRate);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertRepaidEventApprox({
                eventIndex: 2,
                expectedRepaidAmount: depositAmount +
                    accrualsForUp(depositAmount, loanDuration, _5p) -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
                entries: entries
            });
        }

        uint256 expectedYieldAfterLoanOne = RAY +
            accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
            accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(depositAmount, RAY);

        uint256 expectedYieldFactorAfterLoanTwo = expectedYieldAfterLoanOne +
            (accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate)).divDown(
                    depositAmount + depositAmount.divUp(expectedYieldAfterLoanOne, RAY),
                    RAY
                );

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactorAfterLoanTwo,
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount.mul(expectedYieldFactorAfterLoanTwo, RAY),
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
                creationTimestamp: 1,
                optOutLoanId: 2,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });

        uint256 borrowedOptedOutPosition = depositAmount.mulUp(depositAmount).divDown(
            2 *
                depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mul(interestFeesRate)
        );
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowedOptedOutPosition, loanDuration, _5p) -
                accrualsForDown(borrowedOptedOutPosition, loanDuration, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowedOptedOutPosition, loanDuration, _5p) -
                accrualsForDown(borrowedOptedOutPosition, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * depositAmount).mulUp(borrowingFeesRate);
        interestFees = accrualsForUp(depositAmount, loanDuration, _5p).mulDown(interestFeesRate) * 2;

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOptOutDetachedNewEpochPosition(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);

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
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionId, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY),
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
                    endOfLoanValue: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
                })
            }),
            rate: _5p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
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
            expectedCurrentValue: borrowAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: borrowAmount
        });

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) -
                    accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(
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

        borrowFees = (borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);
        interestFees =
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOptOutEarlyRepayOneTickBorrowManyEpochs(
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

        uint256 positionIdBaseEpoch = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        skip(timeDelta / 2);
        uint256 positionIdNewEpoch = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta / 2);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionIdBaseEpoch, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionIdBaseEpoch);

        vm.expectEmit(true, false, false, true);
        emit OptedOut(positionIdNewEpoch, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionIdNewEpoch);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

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
            accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mul(interestFeesRate).div(
                depositAmount,
                RAY
            );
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

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBaseEpoch,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta / 2,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdNewEpoch,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionIdBaseEpoch,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionIdNewEpoch,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                accrualsForDown(borrowAmount, timeDelta / 2, _5p).mul(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                accrualsForDown(borrowAmount, timeDelta / 2, _5p).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        interestFees =
            accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, timeDelta / 2, _5p).mul(interestFeesRate);

        borrowFees = (depositAmount + borrowAmount).mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
