// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLBorrowerRepayTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;
    uint256 yieldFactorLoanOne;
    uint256 positionOne;
    uint256 positionTwo;
    uint256 expectedInterestFees;
    uint256[] rates;
    uint256 positionIdExit;
    uint256 positionIdBuyer;
    uint256 expectedBorrowedAmount;
    uint256 borrowedExitingPosition;
    uint256 borrowedBuyingPosition;
    uint256 lateRepayFees;

    uint256 realizedAccruals;
    uint256 accrualsInterest;
    uint256 exitFees;
    uint256 borrowFees;
    uint256 withdrawalFees;

    uint256 lateRepayFeePositionOne;
    uint256 lateRepayFeePositionTwo;
    uint256 interestFeesPositionOne;
    uint256 interestFeesPositionTwo;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        for (uint256 i = 0; i < (maxRate - minRate) / rateSpacing; i++) {
            rates.push(minRate + i * rateSpacing);
        }

        vm.label(address(this), 'RCLBorrowerRepayTest contract');
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
    }

    function testRepayUnauthorizedRepayerRevert() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_REPAYER.selector);
        revolvingCreditLineInstance.repay();
    }

    function testNonStandardPhaseRepayRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        // Non Standard Repayment
        vm.startPrank(governance, governance);
        vm.mockCall(
            address(revolvingCreditLineInstance),
            abi.encodeWithSelector(IPool.CUSTODIAN.selector),
            abi.encode(revolvingCreditLineInstance.CUSTODIAN())
        );

        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);

        skip(10 days);

        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.repay();
    }

    function testNoRunningLoanRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_NO_LOAN_RUNNING.selector);
        revolvingCreditLineInstance.repay();
    }

    function testStartNonStandardProcedureRepay() public {
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        skip(loanDuration);

        // Non Standard Repayment
        vm.startPrank(governance, governance);
        FreeERC20 token = new FreeERC20();
        PoolCustodian custodian = new PoolCustodian(rolesManager, token);

        vm.mockCall(
            address(revolvingCreditLineInstance),
            abi.encodeWithSelector(IPool.CUSTODIAN.selector),
            abi.encode(custodian)
        );

        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        vm.stopPrank();

        // Repay
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.CLOSED,
            expectedTotalBorrowed: 0,
            expectedTotalToBeRepaid: 0
        });
    }

    function testBorrowRepayDifferentAddressesDistinctRoles(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), lenderTwo);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.prank(lenderTwo, lenderTwo);
        token.approve(address(revolvingCreditLineInstance), 2 * borrowAmount);

        vm.prank(lenderTwo, lenderTwo);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 4,
            from: lenderTwo,
            to: rclAddress,
            expectedAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p),
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 5,
            from: rclAddress,
            to: custodian,
            expectedAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
    }

    function testRepaymentPeriodRepayOneTickBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 4,
            from: borrower,
            to: rclAddress,
            expectedAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p),
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 5,
            from: rclAddress,
            to: custodian,
            expectedAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOnMaturityRepayOneTickBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayOneTickBorrowBaseEpoch(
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

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration + timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        lateRepayFees = accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate);

        expectedInterestFees = (accrualsForUp(borrowAmount, loanDuration, _5p) + lateRepayFees).mulDown(
            interestFeesRate
        );

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedLateRepayTimeDelta: timeDelta,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(borrowAmount, loanDuration, _5p) + lateRepayFees).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        lateRepayFees -
                        expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testOnMaturityRepayOneTickTwoBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        // Permissions & setup

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(loanDuration - timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount / 2, loanDuration, _5p) +
                accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount / 2, loanDuration, _5p) +
                accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                        accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                        expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayOneTickTwoBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, 2 * minDepositAmount, depositAmount);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 1, loanDuration);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(loanDuration - timeDelta + timeDeltaLateRepay);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        lateRepayFees = accrualsForUp(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate);

        expectedInterestFees =
            accrualsForUp(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            lateRepayFees.mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount / 2, loanDuration, _5p) +
                accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                lateRepayFees -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount / 2, loanDuration, _5p) +
                accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                        lateRepayFees).divDown(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                        accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                        lateRepayFees -
                        expectedInterestFees,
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
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepaymentPeriodRepayOneTickTwoEpochs(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount *
                2 +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount +
                depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p),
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 positionOneAccrualsNetFees = accrualsForDown(borrowAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
            (accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount - borrowAmount, loanDuration - timeDelta, _5p)).mulUp(interestFeesRate);

        yieldFactorLoanOne = RAY + positionOneAccrualsNetFees.divUp(depositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (depositAmount -
                            accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
                            accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p)).divUp(yieldFactorLoanOne, RAY),
                    borrowed: 0,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                        expectedInterestFees,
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
            positionId: positionOne,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionTwo,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount + positionOneAccrualsNetFees,
            expectedUnborrowedAmount: depositAmount + positionOneAccrualsNetFees,
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate)),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate)),
            expectedBorrowedAmount: 0
        });

        borrowFees = (depositAmount + borrowAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayOneTickTwoEpochsBorrows(
        uint256 depositAmount,
        uint256 timeDeltaLateRepay,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 1, loanDuration);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        skip(loanDuration - timeDelta + timeDeltaLateRepay);
        vm.prank(borrower, borrower);
        vm.recordLogs();

        lateRepayFeePositionOne = accrualsForUp(depositAmount, timeDeltaLateRepay, lateRepaymentFeeRate);
        lateRepayFeePositionTwo = accrualsForUp(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate);

        lateRepayFees = lateRepayFeePositionTwo + lateRepayFeePositionOne;
        {
            revolvingCreditLineInstance.repay();
            Vm.Log[] memory entries = vm.getRecordedLogs();

            expectedInterestFees =
                accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
                lateRepayFees.mulDown(interestFeesRate);

            assertTickRepaidEventApprox({
                eventIndex: 2,
                expectedRate: _5p,
                expectedAvailableAmount: depositAmount *
                    2 +
                    accrualsForUp(borrowAmount, loanDuration, _5p) +
                    accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
                    lateRepayFees -
                    expectedInterestFees,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: 3,
                expectedRepaidAmount: borrowAmount +
                    depositAmount +
                    accrualsForUp(borrowAmount, loanDuration, _5p) +
                    accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
                    lateRepayFees -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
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
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p),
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        interestFeesPositionOne = (lateRepayFeePositionOne +
            accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) +
            accrualsForDown(borrowAmount, loanDuration, _5p)).mulDown(interestFeesRate);

        interestFeesPositionTwo = (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) + lateRepayFeePositionTwo)
            .mulDown(interestFeesRate);

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
            accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p).divDown(depositAmount, RAY) +
            lateRepayFeePositionOne.divDown(depositAmount, RAY) -
            interestFeesPositionOne.divUp(depositAmount, RAY);

        uint256 adjustedDeposits = depositAmount +
            (depositAmount -
                interestFeesPositionTwo +
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) + lateRepayFeePositionTwo)).divUp(
                    yieldFactorLoanOne,
                    RAY
                );

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: adjustedDeposits,
                    borrowed: 0,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) +
                        lateRepayFees -
                        expectedInterestFees,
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
            positionId: positionOne,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionTwo,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionOne +
                lateRepayFeePositionOne,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionOne +
                lateRepayFeePositionOne,
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionTwo +
                lateRepayFeePositionTwo,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionTwo +
                lateRepayFeePositionTwo,
            expectedBorrowedAmount: 0
        });

        borrowFees = (depositAmount + borrowAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayTwoLoanCyclesSingleBorrow(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        {
            vm.prank(borrower, borrower);
            vm.recordLogs();
            revolvingCreditLineInstance.repay();
            Vm.Log[] memory entriesFirstRepay = vm.getRecordedLogs();

            expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

            assertTickRepaidEventApprox({
                eventIndex: 1,
                expectedRate: _5p,
                expectedAvailableAmount: depositAmount +
                    accrualsForUp(borrowAmount, loanDuration, _5p) -
                    expectedInterestFees,
                entries: entriesFirstRepay
            });
            assertRepaidEventApprox({
                eventIndex: 2,
                expectedRepaidAmount: borrowAmount +
                    accrualsForUp(borrowAmount, loanDuration, _5p) -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
                entries: entriesFirstRepay
            });
        }

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                2 *
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });
        assertLoanWithId({
            loanId: 2,
            expectedCurrentLoanMaturity: timeDelta + loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
            expectedInterestFees.divUp(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        2 *
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        2 *
                        expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                2 *
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                2 *
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                2 *
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                2 *
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: 2 * expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayTwoLoanCycleTwoBaseEpochs(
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

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration + timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entriesFirstRepay = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            entries: entriesFirstRepay
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entriesFirstRepay
        });

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration + timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                2 *
                (accrualsForUp(borrowAmount, loanDuration, _5p) +
                    accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                    expectedInterestFees),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        assertCurrentLoan({
            expectedCurrentLoanId: 2,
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
            expectedLateRepayTimeDelta: timeDelta,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });
        assertLoanWithId({
            loanId: 2,
            expectedCurrentLoanMaturity: timeDelta + 2 * loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: timeDelta,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (2 *
                        (accrualsForDown(borrowAmount, loanDuration, _5p) +
                            accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate))).div(depositAmount, RAY) -
                    (2 * expectedInterestFees).divUp(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        2 *
                        (accrualsForDown(borrowAmount, loanDuration, _5p) +
                            accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                            expectedInterestFees),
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                    expectedInterestFees),
            expectedUnborrowedAmount: depositAmount +
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                    expectedInterestFees),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: 2 * expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepaymentPeriodRepayTwoPartialBorrowsFromSameNewEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);
        // Permissions & setup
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

        vm.startPrank(borrower, borrower);

        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);

        expectedInterestFees =
            accrualsForUp(2 * borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, loanDuration, _5p).mulDown(interestFeesRate);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

        vm.stopPrank();

        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: minDepositAmount +
                depositAmount +
                accrualsForUp(borrowAmount * 2, loanDuration, _5p) +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: minDepositAmount +
                2 *
                borrowAmount +
                accrualsForUp(borrowAmount * 2, loanDuration, _5p) +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(minDepositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount +
                            accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                            accrualsForDown(2 * borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)).divDown(
                                yieldFactorLoanOne,
                                RAY
                            ),
                    borrowed: 0,
                    available: depositAmount +
                        minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                        expectedInterestFees,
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
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)),
            expectedUnborrowedAmount: depositAmount +
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayTwoPartialBorrowsFromSameNewEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 1, loanDuration);

        // Permissions & setup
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

        vm.startPrank(borrower, borrower);

        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration + timeDeltaLateRepay);

        lateRepayFeePositionOne = accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate);
        lateRepayFeePositionTwo = accrualsForDown(2 * borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate);
        expectedInterestFees =
            accrualsForUp(2 * borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            lateRepayFeePositionOne.mulDown(interestFeesRate) +
            lateRepayFeePositionTwo.mulDown(interestFeesRate);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        vm.stopPrank();

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: minDepositAmount +
                depositAmount +
                accrualsForUp(borrowAmount * 2, loanDuration, _5p) +
                accrualsForUp(minDepositAmount, loanDuration, _5p) +
                lateRepayFeePositionOne +
                lateRepayFeePositionTwo -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: minDepositAmount +
                2 *
                borrowAmount +
                accrualsForUp(borrowAmount * 2, loanDuration, _5p) +
                lateRepayFeePositionOne +
                lateRepayFeePositionTwo +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedBorrowed: 2 * borrowAmount,
            expectedAccruals: accrualsForUp(borrowAmount * 2, loanDuration, _5p),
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) +
            lateRepayFeePositionOne.divDown(minDepositAmount, RAY) -
            (accrualsForDown(minDepositAmount, loanDuration, _5p) + lateRepayFeePositionOne)
                .mulDown(interestFeesRate)
                .divDown(minDepositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount +
                            accrualsForDown(2 * borrowAmount, loanDuration, _5p) +
                            lateRepayFeePositionTwo -
                            (accrualsForDown(2 * borrowAmount, loanDuration, _5p) + lateRepayFeePositionTwo).mul(
                                interestFeesRate
                            )).divDown(yieldFactorLoanOne, RAY),
                    borrowed: 0,
                    available: depositAmount +
                        minDepositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) +
                        lateRepayFeePositionOne +
                        lateRepayFeePositionTwo +
                        accrualsForDown(2 * borrowAmount, loanDuration, _5p) -
                        expectedInterestFees,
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
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                    (accrualsForUp(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate)).mulDown(
                            interestFeesRate
                        )),
            expectedUnborrowedAmount: depositAmount +
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                    (accrualsForUp(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate)).mulDown(
                            interestFeesRate
                        )),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayBaseEpochOptedOutPositionAssociatedLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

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
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayBaseEpochOptedOutPositionAssociatedLoan(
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
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(loanDuration + timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedLateRepayTimeDelta: timeDelta,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate)).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDelta, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayNewEpochOptedOutPositionAssociatedLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionTwo);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        interestFeesPositionOne =
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(depositAmount - borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionOne,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount +
                depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p),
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
            accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p).divDown(depositAmount, RAY) -
            interestFeesPositionOne.divUp(depositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
                        accrualsForUp(borrowAmount, loanDuration, _5p) +
                        accrualsForUp(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                        interestFeesPositionOne,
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
            positionId: positionOne,
            expectedOwner: lenderOne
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
            positionId: positionTwo,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionOne,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) -
                interestFeesPositionOne,
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate)),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate)),
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + depositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayNewEpochOptedOutPositionAssociatedLoan(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 1, loanDuration);

        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionTwo);
        skip(loanDuration - timeDelta + timeDeltaLateRepay);
        vm.prank(borrower, borrower);
        vm.recordLogs();

        lateRepayFeePositionOne = accrualsForUp(depositAmount, timeDeltaLateRepay, lateRepaymentFeeRate);
        lateRepayFeePositionTwo = accrualsForUp(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate);

        interestFeesPositionOne =
            lateRepayFeePositionOne.mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(depositAmount - borrowAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        {
            revolvingCreditLineInstance.repay();
            Vm.Log[] memory entries = vm.getRecordedLogs();

            expectedInterestFees =
                accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
                accrualsForUp(depositAmount + borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(
                    interestFeesRate
                );

            assertTickRepaidEventApprox({
                eventIndex: 2,
                expectedRate: _5p,
                expectedAvailableAmount: depositAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) +
                    accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) +
                    lateRepayFeePositionOne -
                    interestFeesPositionOne,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: 3,
                expectedRepaidAmount: borrowAmount +
                    depositAmount +
                    accrualsForUp(borrowAmount, loanDuration, _5p) +
                    accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
                    lateRepayFeePositionOne +
                    lateRepayFeePositionTwo -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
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
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p),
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
            accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p).divDown(depositAmount, RAY) +
            lateRepayFeePositionOne.divDown(depositAmount, RAY) -
            interestFeesPositionOne.divUp(depositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
                        accrualsForDown(borrowAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) +
                        lateRepayFeePositionOne -
                        interestFeesPositionOne,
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
            positionId: positionOne,
            expectedOwner: lenderOne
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
            positionId: positionTwo,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) +
                lateRepayFeePositionOne -
                interestFeesPositionOne,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount - borrowAmount, loanDuration - timeDelta, _5p) +
                lateRepayFeePositionOne -
                interestFeesPositionOne,
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) + lateRepayFeePositionTwo).mulDown(
                    interestFeesRate
                ) +
                accrualsForUp(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p) -
                (accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p) + lateRepayFeePositionTwo).mulDown(
                    interestFeesRate
                ) +
                accrualsForUp(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + depositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayFurtherBorrowBaseEpochOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(timeDelta);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(loanDuration - timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount / 2, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount / 2, loanDuration, _5p) +
                accrualsForUp(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                        accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p)).div(depositAmount, RAY) -
                    expectedInterestFees.divUp(depositAmount, RAY),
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
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 2, loanDuration, _5p) +
                accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayFurtherBorrowNewEpochOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, loanDuration - repaymentPeriod, loanDuration);

        // Permissions & setup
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

        vm.startPrank(borrower, borrower);

        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(timeDelta);

        expectedInterestFees =
            accrualsForUp(2 * borrowAmount, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, loanDuration, _5p).mulDown(interestFeesRate);
        vm.recordLogs();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                accrualsForUp(minDepositAmount, loanDuration, _5p).mulDown(interestFeesRate),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: minDepositAmount +
                2 *
                borrowAmount +
                accrualsForUp(borrowAmount * 2, loanDuration, _5p) +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY) -
            accrualsForDown(minDepositAmount, loanDuration, _5p).mul(interestFeesRate).divDown(minDepositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
                        accrualsForUp(minDepositAmount, loanDuration, _5p).mulDown(interestFeesRate),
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
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)),
            expectedUnborrowedAmount: depositAmount +
                2 *
                (accrualsForDown(borrowAmount, loanDuration, _5p) -
                    accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate)),
            expectedBorrowedAmount: 0
        });

        borrowFees = (2 * borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayExitBaseEpochToBaseEpochDifferentTickAndNewEpochSameTick(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 rateIndex,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        rateIndex = bound(rateIndex, 0, 9);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(rates[rateIndex], depositTwo, lenderTwo);
        skip(timeDelta);

        expectedBorrowedAmount =
            accrualsForDown(borrowAmount, timeDelta, _5p) +
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, rates[rateIndex]),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, rates[rateIndex]);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowAmount,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdExit,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: depositOne - borrowAmount,
                expectedBorrowedAmountToExit: borrowAmount,
                expectedReceivedAmount: expectedBorrowedAmount +
                    depositOne -
                    borrowAmount -
                    accrualsInterest -
                    exitFees,
                expectedExitFees: exitFees,
                entries: entries
            });
            assertPositionState({
                expectedPosition: DataTypes.Position({
                    baseDeposit: depositTwo,
                    rate: rates[rateIndex],
                    epochId: rates[rateIndex] == _5p ? 1 : 0,
                    creationTimestamp: 1,
                    optOutLoanId: 0,
                    detachLoanId: 0,
                    detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                    reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
                }),
                positionId: positionIdBuyer,
                expectedOwner: lenderTwo
            });
            assertPositionGetters({
                positionId: positionIdBuyer,
                expectedCurrentValue: depositTwo,
                expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount,
                expectedBorrowedAmount: expectedBorrowedAmount
            });
            skip(loanDuration - timeDelta);

            assertPositionState({
                expectedPosition: DataTypes.Position({
                    baseDeposit: depositTwo,
                    rate: rates[rateIndex],
                    epochId: rates[rateIndex] == _5p ? 1 : 0,
                    creationTimestamp: 1,
                    optOutLoanId: 0,
                    detachLoanId: 0,
                    detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                    reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
                }),
                positionId: positionIdBuyer,
                expectedOwner: lenderTwo
            });
            assertPositionGetters({
                positionId: positionIdBuyer,
                expectedCurrentValue: depositTwo +
                    accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]),
                expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount,
                expectedBorrowedAmount: expectedBorrowedAmount
            });

            expectedInterestFees = accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex])
                .mulDown(interestFeesRate);
            vm.prank(borrower, borrower);
            vm.recordLogs();
            revolvingCreditLineInstance.repay();
            entries = vm.getRecordedLogs();

            ///@dev the reason the event indices differ when exiting into same tick base epoch to new epoch is that at repay time
            // the event TickRepaid is emited when tick.latestLoanId == currentLoan.id which is the case for fully exited base epochs
            assertTickRepaidEventApprox({
                eventIndex: rates[rateIndex] == _5p ? 1 : 2,
                expectedRate: rates[rateIndex],
                expectedAvailableAmount: depositTwo +
                    accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                    expectedInterestFees,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: rates[rateIndex] == _5p ? 2 : 3,
                expectedRepaidAmount: borrowAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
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

        if (rates[rateIndex] == _5p) {
            assertEpochState({
                expectedPositionsCount: 1,
                rate: _5p,
                epochId: 1,
                expectedBorrowed: expectedBorrowedAmount,
                expectedAccruals: accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]),
                expectedLoanId: 1,
                expectedPrecedingLoanId: 0,
                expectedDeposited: depositTwo,
                expectedIsBaseEpoch: false
            });

            yieldFactorLoanOne = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: yieldFactorLoanOne,
                    loanStartEpochId: 0,
                    currentEpochId: 2,
                    latestLoanId: 1,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: (depositTwo +
                            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                            expectedInterestFees).divUp(yieldFactorLoanOne, RAY),
                        borrowed: 0,
                        available: depositTwo +
                            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                            expectedInterestFees,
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
                rate: rates[rateIndex]
            });
        } else {
            assertEpochState({
                expectedPositionsCount: 0,
                rate: rates[rateIndex],
                epochId: 0,
                expectedBorrowed: 0,
                expectedAccruals: 0,
                expectedLoanId: 1,
                expectedPrecedingLoanId: 0,
                expectedDeposited: 0,
                expectedIsBaseEpoch: true
            });

            yieldFactorLoanOne =
                RAY +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]).divDown(
                    depositTwo,
                    RAY
                ) -
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex])
                    .mul(interestFeesRate)
                    .divDown(depositTwo, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: yieldFactorLoanOne,
                    loanStartEpochId: 0,
                    currentEpochId: 1,
                    latestLoanId: 1,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: depositTwo,
                        borrowed: 0,
                        available: depositTwo +
                            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                            expectedInterestFees,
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
                rate: rates[rateIndex]
            });
        }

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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: rates[rateIndex],
                epochId: rates[rateIndex] == _5p ? 1 : 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });
        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayExitBaseEpochToBaseEpochDifferentTickAndNewEpochSameTick(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 rateIndex,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        rateIndex = bound(rateIndex, 0, 9);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 1, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(rates[rateIndex], depositTwo, lenderTwo);
        skip(timeDelta);

        expectedBorrowedAmount =
            accrualsForDown(borrowAmount, timeDelta, _5p) +
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, rates[rateIndex]),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, rates[rateIndex]);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowAmount,
            loanDuration - timeDelta
        );

        {
            vm.recordLogs();
            vm.prank(lenderOne, lenderOne);
            revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdExit,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: depositOne - borrowAmount,
                expectedBorrowedAmountToExit: borrowAmount,
                expectedReceivedAmount: expectedBorrowedAmount -
                    accrualsInterest +
                    depositOne -
                    borrowAmount -
                    exitFees,
                expectedExitFees: exitFees,
                entries: entries
            });
        }
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: rates[rateIndex],
                epochId: rates[rateIndex] == _5p ? 1 : 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });
        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo,
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });
        skip(loanDuration - timeDelta + timeDeltaLateRepay);

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: rates[rateIndex],
                epochId: rates[rateIndex] == _5p ? 1 : 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        lateRepayFeePositionTwo = accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate);
        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                lateRepayFeePositionTwo,
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]).mulDown(
                interestFeesRate
            ) +
            lateRepayFeePositionTwo.mulDown(interestFeesRate);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            ///@dev the reason the event indices differ when exiting into same tick base epoch to new epoch is that at repay time
            // the event TickRepaid is emited when tick.latestLoanId == currentLoan.id which is the case for fully exited base epochs
            assertTickRepaidEventApprox({
                eventIndex: rates[rateIndex] == _5p ? 1 : 2,
                expectedRate: rates[rateIndex],
                expectedAvailableAmount: depositTwo +
                    accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                    lateRepayFeePositionTwo -
                    expectedInterestFees,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: rates[rateIndex] == _5p ? 2 : 3,
                expectedRepaidAmount: borrowAmount +
                    accrualsForDown(borrowAmount, loanDuration, _5p) +
                    lateRepayFeePositionTwo -
                    expectedInterestFees,
                expectedInterestFees: expectedInterestFees,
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

        if (rates[rateIndex] == _5p) {
            assertEpochState({
                expectedPositionsCount: 1,
                rate: _5p,
                epochId: 1,
                expectedBorrowed: expectedBorrowedAmount,
                expectedAccruals: accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]),
                expectedLoanId: 1,
                expectedPrecedingLoanId: 0,
                expectedDeposited: depositTwo,
                expectedIsBaseEpoch: false
            });

            yieldFactorLoanOne = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne, RAY);
            uint256 adjustedDeposits = (depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                lateRepayFeePositionTwo -
                expectedInterestFees).divUp(yieldFactorLoanOne, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: yieldFactorLoanOne,
                    loanStartEpochId: 0,
                    currentEpochId: 2,
                    latestLoanId: 1,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: adjustedDeposits,
                        borrowed: 0,
                        available: depositTwo +
                            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                            lateRepayFeePositionTwo -
                            expectedInterestFees,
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
                rate: rates[rateIndex]
            });
        } else {
            assertEpochState({
                expectedPositionsCount: 0,
                rate: rates[rateIndex],
                epochId: 0,
                expectedBorrowed: 0,
                expectedAccruals: 0,
                expectedLoanId: 1,
                expectedPrecedingLoanId: 0,
                expectedDeposited: 0,
                expectedIsBaseEpoch: true
            });

            yieldFactorLoanOne =
                RAY +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]).divDown(
                    depositTwo,
                    RAY
                ) +
                lateRepayFeePositionTwo.divDown(depositTwo, RAY) -
                expectedInterestFees.divDown(depositTwo, RAY);

            assertTickStateMultiCycle({
                expectedTick: SimplifiedTick({
                    yieldFactor: yieldFactorLoanOne,
                    loanStartEpochId: 0,
                    currentEpochId: 1,
                    latestLoanId: 1,
                    optedOutPositionsCount: 0,
                    baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                        reconfiguredPositionsCount: 0,
                        positionsCount: 1,
                        adjustedDeposits: depositTwo,
                        borrowed: 0,
                        available: depositTwo +
                            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                            accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                            (accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                                accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate)).mul(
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
                rate: rates[rateIndex]
            });
        }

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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: rates[rateIndex],
                epochId: rates[rateIndex] == _5p ? 1 : 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });
        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, rates[rateIndex]) +
                accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayExitPartialBaseEpochToNewEpochAndBaseEpoch(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 3, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, depositOne / 2, depositOne);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 100, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);
        skip(timeDelta);

        borrowedExitingPosition = depositOne.mulUp(borrowAmount).divDown(depositOne + minDepositAmount);
        borrowedBuyingPosition = minDepositAmount.mulUp(borrowAmount).divDown(depositOne + minDepositAmount);
        uint256 availableBaseEpochPosition = minDepositAmount - borrowedBuyingPosition;

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowedExitingPosition, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowedExitingPosition,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositOne - borrowedExitingPosition,
            expectedBorrowedAmountToExit: borrowedExitingPosition,
            expectedReceivedAmount: expectedBorrowedAmount -
                accrualsInterest +
                depositOne -
                borrowedExitingPosition -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo,
            expectedUnborrowedAmount: depositTwo - (expectedBorrowedAmount - availableBaseEpochPosition),
            expectedBorrowedAmount: expectedBorrowedAmount - availableBaseEpochPosition
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBaseEpochPosition, loanDuration - timeDelta, _5p),
            expectedUnborrowedAmount: depositTwo - (expectedBorrowedAmount - availableBaseEpochPosition),
            expectedBorrowedAmount: expectedBorrowedAmount - availableBaseEpochPosition
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: depositTwo +
                minDepositAmount +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowedBuyingPosition, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedBorrowed: expectedBorrowedAmount - availableBaseEpochPosition,
            expectedAccruals: accrualsForUp(
                expectedBorrowedAmount - availableBaseEpochPosition,
                loanDuration - timeDelta,
                _5p
            ),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositTwo,
            expectedIsBaseEpoch: false
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + minDepositAmount, RAY) +
            (accrualsForDown(availableBaseEpochPosition, loanDuration - timeDelta, _5p)).divDown(
                minDepositAmount,
                RAY
            ) -
            accrualsForDown(availableBaseEpochPosition, loanDuration - timeDelta, _5p).mul(interestFeesRate).divDown(
                minDepositAmount,
                RAY
            ) -
            accrualsForDown(minDepositAmount - availableBaseEpochPosition, loanDuration, _5p)
                .mul(interestFeesRate)
                .divDown(minDepositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        (depositTwo +
                            accrualsForDown(
                                expectedBorrowedAmount - availableBaseEpochPosition,
                                loanDuration - timeDelta,
                                _5p
                            ) -
                            accrualsForDown(
                                expectedBorrowedAmount - availableBaseEpochPosition,
                                loanDuration - timeDelta,
                                _5p
                            ).mul(interestFeesRate)).divUp(yieldFactorLoanOne, RAY),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositTwo +
                        accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) -
                        expectedInterestFees,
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBaseEpochPosition, loanDuration - timeDelta, _5p) -
                accrualsForDown(expectedBorrowedAmount - availableBaseEpochPosition, loanDuration - timeDelta, _5p).mul(
                    interestFeesRate
                ),
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBaseEpochPosition, loanDuration - timeDelta, _5p) -
                accrualsForDown(expectedBorrowedAmount - availableBaseEpochPosition, loanDuration - timeDelta, _5p).mul(
                    interestFeesRate
                ),
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowAmount.mulUp(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayExitPartialBaseEpochToNewEpochAndBaseEpoch(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount + depositOne / 2, depositOne);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);
        skip(timeDelta);

        borrowedExitingPosition = borrowAmount.mulUp(depositOne).divDown(depositOne + minDepositAmount);
        borrowedBuyingPosition = borrowAmount.mulUp(minDepositAmount).divDown(depositOne + minDepositAmount);
        uint256 availableBuyingPosition = minDepositAmount - borrowedBuyingPosition;

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowedExitingPosition, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowedExitingPosition,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositOne - borrowedExitingPosition,
            expectedBorrowedAmountToExit: borrowedExitingPosition,
            expectedReceivedAmount: expectedBorrowedAmount +
                (depositOne - borrowedExitingPosition) -
                accrualsInterest -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo,
            expectedUnborrowedAmount: depositTwo - (expectedBorrowedAmount - availableBuyingPosition),
            expectedBorrowedAmount: expectedBorrowedAmount - availableBuyingPosition
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                accrualsForDown(
                    expectedBorrowedAmount - availableBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ),
            expectedUnborrowedAmount: depositTwo - (expectedBorrowedAmount - availableBuyingPosition),
            expectedBorrowedAmount: expectedBorrowedAmount - availableBuyingPosition
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(expectedBorrowedAmount + borrowedBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate)
                .mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        lateRepayFees =
            accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) +
            accrualsForUp(borrowedBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate);

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: depositTwo +
                minDepositAmount +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowedBuyingPosition, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                lateRepayFees -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedBorrowed: expectedBorrowedAmount - availableBuyingPosition,
            expectedAccruals: accrualsForUp(
                expectedBorrowedAmount - availableBuyingPosition,
                loanDuration - timeDelta,
                _5p
            ),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositTwo,
            expectedIsBaseEpoch: false
        });

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + minDepositAmount, RAY) +
            accrualsForDown(availableBuyingPosition, loanDuration - timeDelta, _5p).divDown(minDepositAmount, RAY) +
            accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).divDown(minDepositAmount, RAY) -
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate).divDown(
                minDepositAmount,
                RAY
            ) -
            accrualsForUp(availableBuyingPosition, loanDuration - timeDelta, _5p).mulDown(interestFeesRate).divDown(
                minDepositAmount,
                RAY
            ) -
            accrualsForUp(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate).divDown(
                minDepositAmount,
                RAY
            );
        uint256 newEpochAccrualsNetFees = accrualsForDown(
            expectedBorrowedAmount - availableBuyingPosition,
            loanDuration - timeDelta,
            _5p
        ) +
            accrualsForUp(expectedBorrowedAmount - availableBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate) -
            (accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                accrualsForUp(
                    expectedBorrowedAmount - availableBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                )).mul(interestFeesRate);

        //TODO needs more precision tolerance for adjusted deposits
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        (depositTwo + newEpochAccrualsNetFees).divUp(yieldFactorLoanOne, RAY),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositTwo +
                        accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) -
                        expectedInterestFees +
                        lateRepayFees,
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                accrualsForDown(
                    expectedBorrowedAmount - availableBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ) -
                (accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                    accrualsForDown(
                        expectedBorrowedAmount - availableBuyingPosition,
                        timeDeltaLateRepay,
                        lateRepaymentFeeRate
                    )).mul(interestFeesRate),
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                accrualsForDown(
                    expectedBorrowedAmount - availableBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ) -
                (accrualsForDown(expectedBorrowedAmount - availableBuyingPosition, loanDuration - timeDelta, _5p) +
                    accrualsForDown(
                        expectedBorrowedAmount - availableBuyingPosition,
                        timeDeltaLateRepay,
                        lateRepaymentFeeRate
                    )).mul(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayExitBaseEpochToBaseEpochSameTick(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);

        borrowedExitingPosition = borrowAmount.mulUp(depositOne).divUp(depositOne + depositTwo);
        borrowedBuyingPosition = borrowAmount.mulUp(depositTwo).divUp(depositOne + depositTwo);

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo + accrualsForDown(borrowedBuyingPosition, timeDelta, _5p),
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount - borrowedBuyingPosition,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowedBuyingPosition
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p),
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount - borrowedBuyingPosition,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowedBuyingPosition
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositTwo +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowedBuyingPosition, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + depositTwo, RAY) +
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(depositTwo, RAY) -
            expectedInterestFees.divDown(depositTwo, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositTwo,
                    borrowed: 0,
                    available: depositTwo +
                        accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) -
                        expectedInterestFees,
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
    }

    function testLateRepayExitBaseEpochToBaseEpochSameTick(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        borrowedExitingPosition = borrowAmount.mulUp(depositOne).divUp(depositOne + depositTwo);
        borrowedBuyingPosition = borrowAmount.mulUp(depositTwo).divUp(depositOne + depositTwo);

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowedExitingPosition, timeDelta, _5p);

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee(
            expectedBorrowedAmount - accrualsInterest + depositOne - borrowedExitingPosition,
            loanDuration - timeDelta
        );

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositOne - borrowedExitingPosition,
            expectedBorrowedAmountToExit: borrowedExitingPosition,
            expectedReceivedAmount: expectedBorrowedAmount -
                accrualsInterest +
                depositOne -
                borrowedExitingPosition -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo + accrualsForDown(borrowedBuyingPosition, timeDelta, _5p),
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount - borrowedBuyingPosition,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowedBuyingPosition
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ),
            expectedUnborrowedAmount: depositTwo - expectedBorrowedAmount - borrowedBuyingPosition,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowedBuyingPosition
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(expectedBorrowedAmount + borrowedBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate)
                .mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositTwo +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowedBuyingPosition, loanDuration, _5p) -
                expectedInterestFees +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ),
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        lateRepayFeePositionTwo = accrualsForDown(
            expectedBorrowedAmount + borrowedBuyingPosition,
            timeDeltaLateRepay,
            lateRepaymentFeeRate
        );

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + depositTwo, RAY) +
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(depositTwo, RAY) -
            expectedInterestFees.divDown(depositTwo, RAY) +
            lateRepayFeePositionTwo.divDown(depositTwo, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositTwo,
                    borrowed: 0,
                    available: depositTwo +
                        accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) -
                        expectedInterestFees +
                        lateRepayFeePositionTwo,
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                lateRepayFeePositionTwo -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                lateRepayFeePositionTwo -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayExitNewEpochToBaseEpochDifferentTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        expectedBorrowedAmount =
            accrualsForDown(borrowAmount, timeDelta, _10p) +
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _10p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositAmount - borrowAmount,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositAmount - borrowAmount,
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: expectedBorrowedAmount + depositAmount - borrowAmount - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount *
                2 +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();
        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount *
                2 +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate),
            entries: entries
        });

        assertTickRepaidEventApprox({
            eventIndex: 3,
            expectedRate: _10p,
            expectedAvailableAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) -
                accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate),
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 4,
            expectedRepaidAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) +
                borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _10p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        // buying tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(
                        depositAmount * 2,
                        RAY
                    ) -
                    accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p)
                        .mulDown(interestFeesRate)
                        .divDown(depositAmount * 2, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: 0,
                    available: depositAmount *
                        2 +
                        accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                        accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate),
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

        // exiting tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _10p).divDown(minDepositAmount, RAY) -
                    accrualsForDown(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate).divDown(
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
                        accrualsForUp(minDepositAmount, loanDuration, _10p) -
                        accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate),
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

        borrowFees = (borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayExitNewEpochToBaseEpochDifferentTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        expectedBorrowedAmount =
            accrualsForDown(borrowAmount, timeDelta, _10p) +
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee(
            (expectedBorrowedAmount + realizedAccruals - accrualsInterest) + (depositAmount - borrowAmount),
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: (depositAmount - borrowAmount),
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: expectedBorrowedAmount -
                accrualsInterest +
                (depositAmount - borrowAmount) -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
        });

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount *
                2 +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate),
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount,
            expectedBorrowedAmount: expectedBorrowedAmount
        });

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate) +
            accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate) +
            accrualsForUp(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();
        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount *
                2 +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) -
                accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(
                    interestFeesRate
                ),
            entries: entries
        });

        assertTickRepaidEventApprox({
            eventIndex: 3,
            expectedRate: _10p,
            expectedAvailableAmount: minDepositAmount +
                accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate) +
                accrualsForUp(minDepositAmount, loanDuration, _10p) -
                accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate) -
                accrualsForUp(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate),
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 4,
            expectedRepaidAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) +
                borrowAmount +
                accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) +
                accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate) +
                accrualsForUp(borrowAmount, loanDuration, _10p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});
        // buying tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(
                        depositAmount * 2,
                        RAY
                    ) +
                    accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).divDown(
                        depositAmount * 2,
                        RAY
                    ) -
                    accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p)
                        .mul(interestFeesRate)
                        .divDown(depositAmount * 2, RAY) -
                    accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate)
                        .mul(interestFeesRate)
                        .divDown(depositAmount * 2, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: 0,
                    available: depositAmount *
                        2 +
                        accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                        accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) -
                        accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(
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

        // exiting tick
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, _10p).divDown(minDepositAmount, RAY) +
                    accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).divDown(
                        minDepositAmount,
                        RAY
                    ) -
                    accrualsForDown(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate).divDown(
                        minDepositAmount,
                        RAY
                    ) -
                    accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate)
                        .mulDown(interestFeesRate)
                        .divDown(minDepositAmount, RAY),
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
                        accrualsForUp(minDepositAmount, loanDuration, _10p) +
                        accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                        accrualsForUp(minDepositAmount, loanDuration, _10p).mulDown(interestFeesRate) -
                        accrualsForDown(minDepositAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mul(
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
            rate: _10p
        });

        borrowFees = (borrowAmount + minDepositAmount).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees +
                expectedInterestFees +
                (borrowAmount + minDepositAmount).mul(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayDoubleExitBaseEpochSameTick(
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
        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionIdTwo = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionThree = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdTwo, type(uint256).max);

        skip(loanDuration - timeDelta);

        expectedBorrowedAmount = 2 * (borrowAmount / 3 + accrualsForUp(borrowAmount / 3, timeDelta, _10p));

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _10p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 3, loanDuration, _10p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _10p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount / 3, loanDuration, _10p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _10p) -
                expectedInterestFees,
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _10p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _10p).div(3 * depositAmount, RAY) +
                    (accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p)).div(depositAmount, RAY) -
                    expectedInterestFees.div(depositAmount, RAY),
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
                        accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                        accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) -
                        expectedInterestFees,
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
            positionId: positionThree,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionThree,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
    }

    function testLateRepayDoubleExitBaseEpochSameTick(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount / 3);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 4);
        timeDelta = bound(timeDelta, 10, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionTwo = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionThree = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionOne, type(uint256).max);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionTwo, type(uint256).max);

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        expectedBorrowedAmount = 2 * (borrowAmount / 3 + accrualsForUp(borrowAmount / 3, timeDelta, _10p));

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _10p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 3, loanDuration, _10p).mulDown(interestFeesRate) +
            accrualsForUp(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _10p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(borrowAmount / 3, loanDuration, _10p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        uint256 yieldFactor = RAY +
            accrualsForDown(borrowAmount, loanDuration, _10p).div(3 * depositAmount, RAY) +
            (accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate)).div(
                    depositAmount,
                    RAY
                ) -
            accrualsForDown(expectedBorrowedAmount + borrowAmount / 3, lateRepaymentFeeRate, timeDeltaLateRepay)
                .mul(interestFeesRate)
                .div(depositAmount, RAY) -
            accrualsForDown(borrowAmount / 3, loanDuration, _10p).mul(interestFeesRate).div(depositAmount, RAY) -
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p).mul(interestFeesRate).div(
                depositAmount,
                RAY
            );

        uint256 availableAmount = depositAmount +
            accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
            accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate) -
            (accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate)).mul(
                    interestFeesRate
                );

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: availableAmount,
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
            positionId: positionThree,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionThree,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 3, loanDuration, _10p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _10p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount / 3, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
    }

    function testRepayExitOnBaseEpochOptedOutPosition(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionIdOptOut = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.optOut(positionIdOptOut);

        borrowedExitingPosition = borrowAmount.mulUp(depositOne).divUp(depositOne + depositTwo);
        borrowedBuyingPosition = borrowAmount.mulUp(depositTwo).divUp(depositOne + depositTwo);

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowedExitingPosition, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowedExitingPosition,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositOne - borrowedExitingPosition,
            expectedBorrowedAmountToExit: borrowedExitingPosition,
            expectedReceivedAmount: expectedBorrowedAmount +
                depositOne -
                borrowedExitingPosition -
                accrualsInterest -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        skip(loanDuration - timeDelta);

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + depositTwo, RAY) +
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(depositTwo, RAY) -
            expectedInterestFees.divDown(depositTwo, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdOptOut,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdOptOut,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayExitOnBaseEpochOptedOutPosition(
        uint256 depositOne,
        uint256 borrowAmount,
        uint256 depositTwo,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositOne);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);
        depositTwo = depositOne * 2;
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionIdOptOut = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.optOut(positionIdOptOut);

        borrowedExitingPosition = borrowAmount.mulUp(depositOne).divUp(depositOne + depositTwo);
        borrowedBuyingPosition = borrowAmount.mulUp(depositTwo).divUp(depositOne + depositTwo);

        expectedBorrowedAmount =
            accrualsForDown(borrowedExitingPosition, timeDelta, _5p) +
            (borrowedExitingPosition + accrualsForDown(borrowedExitingPosition, loanDuration - timeDelta, _5p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        realizedAccruals = accrualsForDown(borrowedExitingPosition, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee(
            (expectedBorrowedAmount - accrualsInterest) + depositOne - borrowedExitingPosition,
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositOne - borrowedExitingPosition,
            expectedBorrowedAmountToExit: borrowedExitingPosition,
            expectedReceivedAmount: expectedBorrowedAmount -
                accrualsInterest +
                (depositOne - borrowedExitingPosition) -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowedBuyingPosition, loanDuration, _5p).mulDown(interestFeesRate) +
            accrualsForUp(expectedBorrowedAmount + borrowedBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate)
                .mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        yieldFactorLoanOne =
            RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositOne + depositTwo, RAY) +
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).divDown(depositTwo, RAY) -
            expectedInterestFees.divDown(depositTwo, RAY) +
            accrualsForDown(expectedBorrowedAmount + borrowedBuyingPosition, timeDeltaLateRepay, lateRepaymentFeeRate)
                .divDown(depositTwo, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 1,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdOptOut,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdOptOut,
            expectedCurrentValue: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositTwo +
                accrualsForDown(borrowedBuyingPosition, loanDuration, _5p) +
                accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(
                    expectedBorrowedAmount + borrowedBuyingPosition,
                    timeDeltaLateRepay,
                    lateRepaymentFeeRate
                ) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
    }

    function testRepayExitOnNewEpochOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionIdBuyerOptedOut = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.optOut(positionIdBuyerOptedOut);

        expectedBorrowedAmount = accrualsForDown(minDepositAmount, timeDelta, _5p) + minDepositAmount;

        realizedAccruals = accrualsForDown(minDepositAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee((expectedBorrowedAmount - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: minDepositAmount,
            expectedReceivedAmount: expectedBorrowedAmount - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyerOptedOut,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount - expectedBorrowedAmount - borrowAmount,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowAmount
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
            positionId: positionIdBuyerOptedOut,
            expectedOwner: lenderTwo
        });

        skip(loanDuration - timeDelta);

        expectedInterestFees =
            accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedBorrowed: expectedBorrowedAmount + borrowAmount,
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });

        yieldFactorLoanOne = RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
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
            positionId: positionIdBuyerOptedOut,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyerOptedOut,
            expectedCurrentValue: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayExitOnNewEpochOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration);
        timeDeltaLateRepay = bound(timeDeltaLateRepay, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionIdBuyerOptedOut = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.optOut(positionIdBuyerOptedOut);

        expectedBorrowedAmount = accrualsForDown(minDepositAmount, timeDelta, _5p) + minDepositAmount;

        realizedAccruals = accrualsForDown(minDepositAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(realizedAccruals, loanDuration - timeDelta, _5p);

        exitFees = getExitFee((expectedBorrowedAmount - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: minDepositAmount,
            expectedReceivedAmount: expectedBorrowedAmount - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyerOptedOut,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount - expectedBorrowedAmount - borrowAmount,
            expectedBorrowedAmount: expectedBorrowedAmount + borrowAmount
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
            positionId: positionIdBuyerOptedOut,
            expectedOwner: lenderTwo
        });

        skip(loanDuration + timeDeltaLateRepay - timeDelta);

        expectedInterestFees =
            accrualsForDown(expectedBorrowedAmount, loanDuration - timeDelta, _5p).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
            accrualsForDown(expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mul(interestFeesRate) +
            accrualsForDown(borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate).mul(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        entries = vm.getRecordedLogs();
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) +
                borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount + borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                expectedInterestFees +
                accrualsForUp(expectedBorrowedAmount + borrowAmount, timeDeltaLateRepay, lateRepaymentFeeRate),
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedBorrowed: expectedBorrowedAmount + borrowAmount,
            expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });

        yieldFactorLoanOne = RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorLoanOne,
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
            expectedLateRepayTimeDelta: timeDeltaLateRepay,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: interestFeesRate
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
            positionId: positionIdBuyerOptedOut,
            expectedOwner: lenderTwo
        });

        assertPositionGetters({
            positionId: positionIdBuyerOptedOut,
            expectedCurrentValue: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowAmount + expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(expectedBorrowedAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowAmount + expectedBorrowedAmount, timeDeltaLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });
        borrowFees = (borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayUnborrowedNewEpoch(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);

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
        skip(loanDuration);

        expectedInterestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount *
                2 +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                expectedInterestFees,
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        depositAmount.divDown(
                            RAY +
                                accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                                expectedInterestFees.div(depositAmount, RAY),
                            RAY
                        ),
                    borrowed: 0,
                    available: depositAmount *
                        2 +
                        accrualsForDown(borrowAmount, loanDuration, _5p) -
                        expectedInterestFees,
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
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowAmount.mulUp(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyTimeLockRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_TIMELOCK.selector);
        revolvingCreditLineInstance.repay();
    }

    function testEarlyRepayNotActiveRevert(uint256 timeDelta) public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        timeDelta = bound(timeDelta, 1, loanDuration - repaymentPeriod - 1);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_REPAY_TOO_EARLY.selector);
        revolvingCreditLineInstance.repay();
    }

    function testEarlyRepayOneTickBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta);

        expectedInterestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p).div(depositAmount, RAY) -
                    expectedInterestFees.div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowAmount.mulUp(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayTwoTickBorrowBaseEpoch(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        uint256 positionIdTwo = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount * 2);
        skip(timeDelta);

        expectedInterestFees =
            accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate) +
            accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(depositAmount, timeDelta, _5p) -
                accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate),
            entries: entries
        });
        assertTickRepaidEventApprox({
            eventIndex: 3,
            expectedRate: _6p,
            expectedAvailableAmount: depositAmount +
                accrualsForUp(depositAmount, timeDelta, _6p) -
                accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate),
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 4,
            expectedRepaidAmount: depositAmount *
                2 +
                accrualsForUp(depositAmount, timeDelta, _5p) +
                accrualsForUp(depositAmount, timeDelta, _6p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedPositionsCount: 0,
            rate: _6p,
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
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
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
                    accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).div(depositAmount, RAY) -
                    accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate).div(depositAmount, RAY),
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
                        accrualsForDown(depositAmount, timeDelta, _5p) -
                        accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate),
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
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, _6p).div(depositAmount, RAY) -
                    accrualsForUp(depositAmount, loanDuration - timeDelta, _6p).div(depositAmount, RAY) -
                    accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate).div(depositAmount, RAY),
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
                        accrualsForDown(depositAmount, timeDelta, _6p) -
                        accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate),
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
            positionId: positionIdOne,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionIdOne,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _5p) -
                accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _5p) -
                accrualsForUp(depositAmount, timeDelta, _5p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _6p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdTwo,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionIdTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _6p) -
                accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _6p) -
                accrualsForUp(depositAmount, timeDelta, _6p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (depositAmount * 2).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayOneTickManyBorrowBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);

        skip(timeDelta / 2);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount / 2);
        skip(timeDelta / 2);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount / 2, timeDelta / 2, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: depositAmount +
                accrualsForDown(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount / 2, timeDelta / 2, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForDown(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount / 2, timeDelta / 2, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount / 2, loanDuration, _5p).div(depositAmount, RAY) +
                    accrualsForDown(borrowAmount / 2, loanDuration - timeDelta / 2, _5p).div(depositAmount, RAY) -
                    accrualsForUp(
                        borrowAmount / 2 + borrowAmount / 2,
                        loanDuration - timeDelta / 2 - timeDelta / 2,
                        _5p
                    ).div(depositAmount, RAY) -
                    expectedInterestFees.div(depositAmount, RAY),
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
                        accrualsForDown(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p) +
                        accrualsForDown(borrowAmount / 2, timeDelta / 2, _5p) -
                        expectedInterestFees,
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
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount / 2, timeDelta / 2, _5p) -
                expectedInterestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount / 2, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount / 2, timeDelta / 2, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayOneTickBorrowManyEpochs(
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
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(timeDelta / 2);
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees =
            accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulDown(interestFeesRate) +
            accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 2,
            expectedRate: _5p,
            expectedAvailableAmount: 2 *
                depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: depositAmount +
                borrowAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        interestFeesPositionOne = accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulDown(
            interestFeesRate
        );

        uint256 yieldFactor = RAY +
            accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY) -
            accrualsForUp(depositAmount, loanDuration - timeDelta / 2 - timeDelta / 2, _5p).div(depositAmount, RAY) -
            interestFeesPositionOne.div(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (depositAmount +
                            accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                            accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulDown(interestFeesRate)).divDown(
                                yieldFactor,
                                RAY
                            ),
                    borrowed: 0,
                    available: 2 *
                        depositAmount +
                        accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) +
                        accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                        expectedInterestFees,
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
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta / 2,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 1,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                interestFeesPositionOne,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                interestFeesPositionOne,
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        borrowFees = (borrowAmount + depositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayOneTickBorrowBaseEpochDetachedPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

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
                        accrualsForDown(borrowAmount, timeDelta, _5p) -
                        expectedInterestFees).divUp(yieldFactor, RAY),
                    borrowed: 0,
                    available: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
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
                    expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testTwoLoanCycleEarlyRepaysWithPositionDetachedTwice(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount / 2);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(0);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

        {
            uint256 expectedInterestFeesFirstRepay = accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(
                interestFeesRate
            );
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertTickRepaidEventApprox({
                eventIndex: 1,
                expectedRate: _5p,
                expectedAvailableAmount: borrowAmount +
                    accrualsForUp(borrowAmount, timeDelta, _5p) -
                    expectedInterestFeesFirstRepay,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: 2,
                expectedRepaidAmount: borrowAmount +
                    accrualsForUp(borrowAmount, timeDelta, _5p) -
                    expectedInterestFeesFirstRepay,
                expectedInterestFees: expectedInterestFeesFirstRepay,
                entries: entries
            });

            expectedInterestFees += expectedInterestFeesFirstRepay;
        }

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount - minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(0);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();

        {
            uint256 expectedInterestFeesSecondRepay = accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p)
                .mulDown(interestFeesRate);

            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertTickRepaidEventApprox({
                eventIndex: 1,
                expectedRate: _5p,
                expectedAvailableAmount: borrowAmount -
                    minDepositAmount +
                    accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p) -
                    expectedInterestFeesSecondRepay,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: 2,
                expectedRepaidAmount: borrowAmount -
                    minDepositAmount +
                    accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p) -
                    expectedInterestFeesSecondRepay,
                expectedInterestFees: expectedInterestFeesSecondRepay,
                entries: entries
            });

            expectedInterestFees += expectedInterestFeesSecondRepay;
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
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 2,
            expectedPrecedingLoanId: 1,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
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

        assertLoanWithId({
            loanId: 1,
            expectedCurrentLoanMaturity: loanDuration + 1,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });
        assertLoanWithId({
            loanId: 2,
            expectedCurrentLoanMaturity: timeDelta + 1 + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);
        uint256 adjustedDepositsAfterFirstLoan = (borrowAmount +
            accrualsForDown(borrowAmount, timeDelta, _5p) -
            accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate)).divUp(yieldFactor, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor +
                    (accrualsForDown(borrowAmount - minDepositAmount, loanDuration, _5p)).div(
                        adjustedDepositsAfterFirstLoan,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: (borrowAmount -
                        minDepositAmount +
                        accrualsForDown(borrowAmount - minDepositAmount, timeDelta, _5p) -
                        accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p).mulDown(interestFeesRate)).divUp(
                            yieldFactor +
                                accrualsForDown(borrowAmount - minDepositAmount, loanDuration, _5p).div(
                                    adjustedDepositsAfterFirstLoan,
                                    RAY
                                ),
                            RAY
                        ),
                    borrowed: 0,
                    available: borrowAmount -
                        minDepositAmount +
                        accrualsForDown(borrowAmount - minDepositAmount, timeDelta, _5p) -
                        accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p).mulDown(interestFeesRate),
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
                detachLoanId: 2,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount - minDepositAmount,
                    expectedAccruals: accrualsForUp(borrowAmount - minDepositAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: borrowAmount -
                minDepositAmount +
                accrualsForDown(borrowAmount - minDepositAmount, timeDelta, _5p) -
                accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p).mulDown(interestFeesRate),
            expectedUnborrowedAmount: borrowAmount -
                minDepositAmount +
                accrualsForDown(borrowAmount - minDepositAmount, timeDelta, _5p) -
                accrualsForUp(borrowAmount - minDepositAmount, timeDelta, _5p).mulDown(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        withdrawalFees =
            (depositAmount - borrowAmount).mulUp(withdrawalFeesRate) +
            (accrualsForDown(borrowAmount, timeDelta, _5p) -
                accrualsForDown(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate) +
                minDepositAmount).mulUp(withdrawalFeesRate);

        borrowFees = (borrowAmount + borrowAmount - minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowFees + expectedInterestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayOneTickBorrowBaseEpochDetachOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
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
                    expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayOneTickBorrowBaseEpochOptOutDetachedPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 10, loanDuration - repaymentPeriod - 1);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(timeDelta);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + accrualsForUp(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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
            expectedEarlyRepayTimeDelta: loanDuration - timeDelta,
            expectedInterestFeesRate: interestFeesRate
        });

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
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
                    expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount + accrualsForDown(borrowAmount, timeDelta, _5p) - expectedInterestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, timeDelta, _5p) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayOneTickBorrowBaseEpochDetachOptedOutPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, loanDuration);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        skip(loanDuration + timeDeltaIntoLateRepay);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = (accrualsForUp(borrowAmount, loanDuration, _5p) +
            accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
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
                    expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p)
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
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testLateRepayOneTickBorrowBaseEpochOptedOutDetachedPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, loanDuration);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);

        skip(loanDuration + timeDeltaIntoLateRepay);

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        expectedInterestFees = (accrualsForUp(borrowAmount, loanDuration, _5p) +
            accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mulDown(interestFeesRate);

        assertTickRepaidEventApprox({eventIndex: 1, expectedRate: _5p, expectedAvailableAmount: 0, entries: entries});
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedInterestFees: expectedInterestFees,
            entries: entries
        });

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

        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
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
                    expectedAccruals: accrualsForUp(borrowAmount, loanDuration, _5p)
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
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                expectedInterestFees,
            expectedBorrowedAmount: 0
        });

        withdrawalFees = (depositAmount - borrowAmount).mulUp(withdrawalFeesRate);
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: expectedInterestFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
