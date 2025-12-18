// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLendersExitTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256[10] internal rates;

    uint256 realizedAccruals;
    uint256 expectedBorrowedAmount;
    uint256 accrualsInterest;
    uint256 exitFeeRate;
    uint256 exitFees;
    uint256 positionIdExit;
    uint256 positionIdBuyer;
    uint256 positionIdBuyerOne;
    uint256 positionIdBuyerTwo;
    uint256 positionIdOne;
    uint256 positionIdTwo;
    uint256 positionIdThree;
    uint256 accrualsSecondExit;
    uint256 expectedBorrowedAmountSecondExit;

    uint256 borrowFees;
    uint256 withdrawalFees;
    uint256 interestFees;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RevolvingCreditLines exit tests');

        for (uint256 i = 0; i < 10; i++) {
            rates[i] = (ONE / 100) * (i + 5);
        }
    }

    function testExitUnauthorizedLenderRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.exit(0, type(uint256).max);
    }

    function testExitNotActiveRevert(uint256 depositAmount, uint256 timeDelta, uint256 ratesIndex) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(rates[ratesIndex], depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(rates[ratesIndex], depositAmount * 2, lenderTwo);
        skip(timeDelta);

        vm.prank(governance, governance);
        revolvingCreditLineInstance.toggleExitEnabled();

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_EXIT_NOT_ACTIVE.selector);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
    }

    function testExitFreezePeriodRevert(uint256 freezePeriod) public {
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
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testExitPoolPhaseNonStandardRevert() public {
        setPhase(DataTypes.PoolPhase.NON_STANDARD);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.exit(0, type(uint256).max);
    }

    function testExitOrderBookPhaseClosedRevert() public {
        setPhase(DataTypes.PoolPhase.CLOSED);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.exit(0, type(uint256).max);
    }

    function testExitOfNotOwnedPositionRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testPartialExitPartiallyBorrowedBaseEpochPositionRevert(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_FULLY_BORROWED.selector);
        revolvingCreditLineInstance.exit(positionIdOne, depositAmount / 2);
    }

    function testPartialExitPartiallyBorrowedNewEpochPositionRevert(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_6p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        positionIdTwo = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_FULLY_BORROWED.selector);
        revolvingCreditLineInstance.exit(positionIdTwo, depositAmount / 2);
    }

    function testExitNoLoanRunningOnTickRevert() public {
        vm.startPrank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_NOT_BORROWED.selector);
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testExitNoLoanRunningOnEpochRevert() public {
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
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testExitOptedOutPositionRevert() public {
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
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testExitAfterMaturityRevert(uint256 timeDelta) public {
        timeDelta = bound(timeDelta, 1, loanDuration);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(loanDuration + timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_CANNOT_EXIT.selector);
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testPartialExitAmountTooHighRevert(uint256 exitAmount) public {
        exitAmount = bound(exitAmount, minDepositAmount + 1, type(uint256).max - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_HIGH.selector);
        revolvingCreditLineInstance.exit(positionIdOne, exitAmount);
    }

    function testPartialExitRemainingAmountTooLowRevert(uint256 exitAmount, uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        exitAmount = bound(exitAmount, depositAmount - minDepositAmount + 2, depositAmount - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_REMAINING_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.exit(positionIdOne, exitAmount);
    }

    function testPartialExitAmountTooLowRevert(uint256 exitAmount, uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        exitAmount = bound(exitAmount, 0, minDepositAmount - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.exit(positionIdOne, exitAmount);
    }

    function testExitNoLiquidityAvailableRevert(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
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
        vm.expectRevert(RevolvingCreditLineErrors.RCL_NO_LIQUIDITY.selector);
        revolvingCreditLineInstance.exit(positionId, type(uint256).max);
    }

    function testExitFromBaseEpochIntoLiquiditySameTickNewEpochNotEnoughFundsAvailableForAccrualsRevert(
        uint256 depositAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 100, loanDuration);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_NO_LIQUIDITY.selector);
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);
    }

    function testExitFromBaseEpochIntoLiquidityLowerTickNewEpochNotEnoughFundsDueToAccrualsRevert(
        uint256 depositAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 1, loanDuration / 2);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        skip(timeDelta);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_NO_LIQUIDITY.selector);
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);
    }

    function testExitFromBaseEpochIntoLiquiditySameTickNewEpoch(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 ratesIndex
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(rates[ratesIndex], depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(rates[ratesIndex], depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount, timeDelta, rates[ratesIndex]);

        expectedBorrowedAmount = (depositAmount +
            accrualsForDown(depositAmount, loanDuration - timeDelta, rates[ratesIndex])).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, rates[ratesIndex]),
                RAY
            );

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, rates[ratesIndex]),
            loanDuration - timeDelta,
            rates[ratesIndex]
        );

        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.exit(
            positionIdExit,
            type(uint256).max
        );
        exitFees = getExitFee(expectedBorrowedAmount + realizedAccruals - accrualsInterest, loanDuration - timeDelta);
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertERC20Transfer({
            eventIndex: 4,
            from: custodian,
            to: rclAddress,
            expectedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 6,
            from: rclAddress,
            to: lenderOne,
            expectedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            entries: entries
        });

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, exitFees, 100, 'returned fees error');

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: rates[ratesIndex],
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount, loanDuration, rates[ratesIndex]).divDown(depositAmount, RAY),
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
                    positionsCount: 1,
                    toBeAdjusted: 2 *
                        depositAmount +
                        accrualsForDown(
                            expectedBorrowedAmount + realizedAccruals,
                            loanDuration - timeDelta,
                            rates[ratesIndex]
                        ),
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: 2 * depositAmount - expectedBorrowedAmount - realizedAccruals,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: rates[ratesIndex]
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: rates[ratesIndex],
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount,
            expectedTotalToBeRepaid: depositAmount + accrualsForDown(depositAmount, loanDuration, rates[ratesIndex])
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

        borrowFees = depositAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitPartiallyMatchedBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 ratesIndex
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        uint256 newDepositRate = rates[ratesIndex] == _10p ? _11p : rates[ratesIndex];
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(newDepositRate, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _10p);

        expectedBorrowedAmount = (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _10p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, newDepositRate),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            newDepositRate
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        exitFees = getExitFee(
            (depositAmount - borrowAmount + expectedBorrowedAmount + realizedAccruals - accrualsInterest),
            loanDuration - timeDelta
        );

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositAmount - borrowAmount,
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: depositAmount -
                borrowAmount +
                expectedBorrowedAmount +
                realizedAccruals -
                accrualsInterest -
                exitFees,
            expectedExitFees: exitFees,
            entries: vm.getRecordedLogs()
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: newDepositRate,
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _10p).divDown(depositAmount, RAY),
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
            rate: _10p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, newDepositRate)
                        .divDown(2 * depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: 2 * depositAmount,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: 2 * depositAmount - expectedBorrowedAmount - realizedAccruals,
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
            rate: newDepositRate
        });
        assertEpochState({
            expectedPositionsCount: 0,
            rate: _10p,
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
            rate: newDepositRate,
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _10p)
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

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromBaseEpochIntoLiquidityOtherTickBaseEpoch(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 ratesIndex
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        uint256 newDepositRate = rates[ratesIndex] == _10p ? _11p : rates[ratesIndex];
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(newDepositRate, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount, timeDelta, _10p);

        expectedBorrowedAmount = (depositAmount + accrualsForDown(depositAmount, loanDuration - timeDelta, _10p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, newDepositRate),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            newDepositRate
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        exitFees = getExitFee(expectedBorrowedAmount + realizedAccruals - accrualsInterest, loanDuration - timeDelta);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: newDepositRate,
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _10p).divDown(depositAmount, RAY),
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
            rate: _10p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, newDepositRate)
                        .divDown(2 * depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: 2 * depositAmount,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: 2 * depositAmount - expectedBorrowedAmount - realizedAccruals,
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
            rate: newDepositRate
        });
        assertEpochState({
            expectedPositionsCount: 0,
            rate: _10p,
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
            rate: newDepositRate,
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount,
            expectedTotalToBeRepaid: depositAmount + accrualsForDown(depositAmount, loanDuration, _10p)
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

        borrowFees = depositAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromBaseEpochIntoLiquidityOtherTickNewEpoch(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 ratesIndex
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        uint256 newDepositRate = rates[ratesIndex] == _10p ? _11p : rates[ratesIndex];
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(newDepositRate, minDepositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(newDepositRate, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount, timeDelta, _10p);

        expectedBorrowedAmount = (depositAmount + accrualsForDown(depositAmount, loanDuration - timeDelta, _10p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, newDepositRate),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            newDepositRate
        );

        exitFees = getExitFee(expectedBorrowedAmount + realizedAccruals - accrualsInterest, loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: newDepositRate,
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _10p).divDown(depositAmount, RAY),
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
            rate: _10p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(minDepositAmount, loanDuration, newDepositRate).divDown(minDepositAmount, RAY),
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
                    toBeAdjusted: 2 *
                        depositAmount +
                        accrualsForDown(
                            expectedBorrowedAmount + realizedAccruals,
                            loanDuration - timeDelta,
                            newDepositRate
                        ),
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: 2 * depositAmount - expectedBorrowedAmount - realizedAccruals,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: newDepositRate
        });
        assertEpochState({
            expectedPositionsCount: 0,
            rate: _10p,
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
            rate: newDepositRate,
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
            rate: newDepositRate,
            epochId: 1,
            expectedBorrowed: expectedBorrowedAmount + realizedAccruals,
            expectedAccruals: accrualsForDown(
                expectedBorrowedAmount + realizedAccruals,
                loanDuration - timeDelta,
                newDepositRate
            ),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount * 2,
            expectedIsBaseEpoch: false
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount + minDepositAmount,
            expectedTotalToBeRepaid: depositAmount +
                accrualsForUp(depositAmount, loanDuration, _10p) +
                minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, newDepositRate)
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

        borrowFees = (depositAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromBaseEpochIntoLiquidityOtherTickBaseEpochAndNewEpoch(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 ratesIndex
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);
        ratesIndex = bound(ratesIndex, 0, rates.length - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        uint256 newDepositRate = rates[ratesIndex] == _10p ? _11p : rates[ratesIndex];
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyerOne = revolvingCreditLineInstance.deposit(newDepositRate, 2 * minDepositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyerTwo = revolvingCreditLineInstance.deposit(newDepositRate, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount, timeDelta, _10p);

        expectedBorrowedAmount = (depositAmount + accrualsForDown(depositAmount, loanDuration - timeDelta, _10p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, newDepositRate),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            newDepositRate
        );

        exitFees = getExitFee(expectedBorrowedAmount + realizedAccruals - accrualsInterest, loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyerOne,
            expectedCurrentValue: 2 * minDepositAmount + accrualsForDown(minDepositAmount, timeDelta, newDepositRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: 2 * minDepositAmount
        });
        assertPositionGetters({
            positionId: positionIdBuyerTwo,
            expectedCurrentValue: 2 * depositAmount,
            expectedUnborrowedAmount: 2 *
                depositAmount -
                (expectedBorrowedAmount + realizedAccruals - minDepositAmount),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals - minDepositAmount
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: minDepositAmount * 2,
                rate: newDepositRate,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyerOne,
            expectedOwner: lenderTwo
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: newDepositRate,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyerTwo,
            expectedOwner: lenderTwo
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _10p).divDown(depositAmount, RAY),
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
            rate: _10p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(minDepositAmount, loanDuration, newDepositRate) +
                        accrualsForDown(minDepositAmount, loanDuration - timeDelta, newDepositRate)).divDown(
                            2 * minDepositAmount,
                            RAY
                        ),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: 2 * minDepositAmount,
                    borrowed: 2 * minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: 2 *
                        depositAmount +
                        accrualsForDown(
                            expectedBorrowedAmount + realizedAccruals - minDepositAmount,
                            loanDuration - timeDelta,
                            newDepositRate
                        ),
                    borrowed: expectedBorrowedAmount + realizedAccruals - minDepositAmount,
                    available: 2 * depositAmount - (expectedBorrowedAmount + realizedAccruals - minDepositAmount),
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: newDepositRate
        });
        assertEpochState({
            expectedPositionsCount: 0,
            rate: _10p,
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
            rate: newDepositRate,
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
            rate: newDepositRate,
            epochId: 1,
            expectedBorrowed: expectedBorrowedAmount + realizedAccruals - minDepositAmount,
            expectedAccruals: accrualsForDown(
                expectedBorrowedAmount + realizedAccruals - minDepositAmount,
                loanDuration - timeDelta,
                newDepositRate
            ),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount * 2,
            expectedIsBaseEpoch: false
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount + minDepositAmount,
            expectedTotalToBeRepaid: depositAmount +
                accrualsForUp(depositAmount, loanDuration, _10p) +
                minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, newDepositRate)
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

        borrowFees = (depositAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromBaseEpochIntoTwoTicksLiquidity(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 6, maxBorrowableAmount);
        uint256 borrowAmount = depositAmount / 2;
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        // base epoch is partially filled, so there is in theory available capacity for a further borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyerOne = revolvingCreditLineInstance.deposit(_5p, depositAmount / 3, lenderTwo);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyerTwo = revolvingCreditLineInstance.deposit(_7p, depositAmount / 3, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _6p);

        uint256 accrualsAllocatedLowerTick = realizedAccruals.mulDown(depositAmount / 3).divDown(
            (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _6p)).div(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            ) + realizedAccruals
        );

        uint256 accrualsAllocatedHigherTick = realizedAccruals - accrualsAllocatedLowerTick;
        uint256 borrowedFromLowerTick = depositAmount / 3 - accrualsAllocatedLowerTick;

        uint256 borrowedFromHigherTick = ((borrowAmount +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _6p)) -
            borrowedFromLowerTick.mulUp(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY)).div(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _7p),
                RAY
            );

        accrualsInterest =
            accrualsForDown(accrualsAllocatedLowerTick, loanDuration - timeDelta, _5p) +
            accrualsForDown(accrualsAllocatedHigherTick, loanDuration - timeDelta, _7p);

        exitFees = getExitFee(
            borrowedFromHigherTick +
                borrowedFromLowerTick +
                realizedAccruals -
                accrualsInterest +
                (depositAmount - borrowAmount),
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);

        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 4,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositAmount - borrowAmount,
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: borrowedFromHigherTick +
                borrowedFromLowerTick +
                accrualsAllocatedHigherTick +
                accrualsAllocatedLowerTick -
                accrualsInterest -
                exitFees +
                (depositAmount - borrowAmount),
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyerOne,
            expectedCurrentValue: depositAmount / 3,
            expectedUnborrowedAmount: depositAmount / 3 - borrowedFromLowerTick - accrualsAllocatedLowerTick,
            expectedBorrowedAmount: borrowedFromLowerTick + accrualsAllocatedLowerTick
        });
        assertPositionGetters({
            positionId: positionIdBuyerTwo,
            expectedCurrentValue: depositAmount / 3,
            expectedUnborrowedAmount: depositAmount / 3 - borrowedFromHigherTick - accrualsAllocatedHigherTick,
            expectedBorrowedAmount: borrowedFromHigherTick + accrualsAllocatedHigherTick
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 3,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyerOne,
            expectedOwner: lenderTwo
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 3,
                rate: _7p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyerTwo,
            expectedOwner: lenderTwo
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _6p).divDown(depositAmount, RAY),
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
            rate: _6p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowedFromLowerTick + accrualsAllocatedLowerTick, loanDuration - timeDelta, _5p)
                        .divDown(depositAmount / 3, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount / 3,
                    borrowed: borrowedFromLowerTick + accrualsAllocatedLowerTick,
                    available: depositAmount / 3 - (borrowedFromLowerTick + accrualsAllocatedLowerTick),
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
                    accrualsForDown(borrowedFromHigherTick + accrualsAllocatedHigherTick, loanDuration - timeDelta, _7p)
                        .divDown(depositAmount / 3, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount / 3,
                    borrowed: borrowedFromHigherTick + accrualsAllocatedHigherTick,
                    available: depositAmount / 3 - (borrowedFromHigherTick + accrualsAllocatedHigherTick),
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
            rate: _7p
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

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _6p)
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

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromNewEpochIntoLiquiditySameTickNewEpoch(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(minDepositAmount, timeDelta, _5p);

        expectedBorrowedAmount = (minDepositAmount + accrualsForDown(minDepositAmount, loanDuration - timeDelta, _5p))
            .divUp(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY);

        accrualsInterest = accrualsForDown(
            accrualsForDown(minDepositAmount, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee(expectedBorrowedAmount + realizedAccruals - accrualsInterest, loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderTwo, lenderTwo);
        (uint256 returnedWithdrawnAmount, uint256 returnedFees) = revolvingCreditLineInstance.exit(
            positionIdExit,
            type(uint256).max
        );
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: minDepositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });
        assertApproxEqAbs(
            returnedWithdrawnAmount,
            expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            100,
            'returned withdrawn amount error'
        );
        assertApproxEqAbs(returnedFees, exitFees, 100, 'returned fees error');

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 2,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderTwo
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 3,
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
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: depositAmount - (expectedBorrowedAmount + realizedAccruals),
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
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
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 2,
            expectedBorrowed: expectedBorrowedAmount + realizedAccruals,
            expectedAccruals: accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });
        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: 2 * minDepositAmount,
            expectedTotalToBeRepaid: 2 * minDepositAmount + accrualsForUp(2 * minDepositAmount, loanDuration, _5p)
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

        borrowFees = (2 * minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFromNewEpochIntoLiquidityLowerTickBaseEpoch(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdExit = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderTwo);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_8p, depositAmount * 2, lenderTwo);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _10p);

        expectedBorrowedAmount = (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _10p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, _8p),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            _8p
        );

        exitFees = getExitFee(
            expectedBorrowedAmount + realizedAccruals - accrualsInterest + (depositAmount - borrowAmount),
            loanDuration - timeDelta
        );

        vm.recordLogs();
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.exit(positionIdExit, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: depositAmount - borrowAmount,
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: expectedBorrowedAmount +
                realizedAccruals -
                accrualsInterest +
                (depositAmount - borrowAmount) -
                exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _8p,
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _10p).divDown(minDepositAmount, RAY),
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
                    available: 0,
                    borrowed: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _10p
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _8p).divDown(
                        depositAmount * 2,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    available: 0,
                    borrowed: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _8p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount + borrowAmount,
            expectedTotalToBeRepaid: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) +
                borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _10p)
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

        borrowFees = (borrowAmount + minDepositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitExitRecipientBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionIdTwo = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionIdThree = revolvingCreditLineInstance.deposit(_7p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);

        uint256 expectedBorrowedAmountFirstExit = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).div(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _6p),
                RAY
            );
        uint256 accrualsFirstExit = accrualsForDown(borrowAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(accrualsFirstExit, loanDuration - timeDelta, _6p);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);
        {
            uint256 exitFeesOne = getExitFee(
                expectedBorrowedAmountFirstExit + accrualsFirstExit - accrualsInterest + (depositAmount - borrowAmount),
                loanDuration - timeDelta
            );
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdOne,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: depositAmount - borrowAmount,
                expectedBorrowedAmountToExit: borrowAmount,
                expectedReceivedAmount: expectedBorrowedAmountFirstExit +
                    accrualsFirstExit -
                    accrualsInterest +
                    (depositAmount - borrowAmount) -
                    exitFeesOne,
                expectedExitFees: exitFeesOne,
                entries: entries
            });
            exitFees += exitFeesOne;
        }
        skip(timeDelta);
        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdTwo, type(uint256).max);

        expectedBorrowedAmountSecondExit = (expectedBorrowedAmountFirstExit +
            accrualsFirstExit +
            accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, loanDuration - 2 * timeDelta, _6p))
            .div(RAY + accrualsForDown(RAY, loanDuration - 2 * timeDelta, _7p), RAY);
        accrualsSecondExit = accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, timeDelta, _6p);

        accrualsInterest = accrualsForDown(accrualsSecondExit, loanDuration - 2 * timeDelta, _7p);

        {
            uint256 exitFeesTwo = getExitFee(
                expectedBorrowedAmountSecondExit +
                    accrualsSecondExit -
                    accrualsInterest +
                    (depositAmount - expectedBorrowedAmountFirstExit - accrualsFirstExit),
                loanDuration - 2 * timeDelta
            );
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 unborrowed = (depositAmount - expectedBorrowedAmountFirstExit - accrualsFirstExit);
            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdTwo,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: depositAmount - expectedBorrowedAmountFirstExit - accrualsFirstExit,
                expectedBorrowedAmountToExit: expectedBorrowedAmountFirstExit + accrualsFirstExit,
                expectedReceivedAmount: expectedBorrowedAmountSecondExit +
                    unborrowed +
                    accrualsSecondExit -
                    accrualsInterest -
                    exitFeesTwo,
                expectedExitFees: exitFeesTwo,
                entries: entries
            });

            exitFees += exitFeesTwo;
        }

        assertTickStateMultiCycle({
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
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, loanDuration - timeDelta, _6p)
                        .div(depositAmount, RAY),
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
            rate: _6p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(
                        expectedBorrowedAmountSecondExit + accrualsSecondExit,
                        loanDuration - 2 * timeDelta,
                        _7p
                    ).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: expectedBorrowedAmountSecondExit + accrualsSecondExit,
                    available: depositAmount - expectedBorrowedAmountSecondExit - accrualsSecondExit,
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
            rate: _7p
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
            positionId: positionIdOne,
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
            positionId: positionIdTwo,
            expectedOwner: address(0)
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _7p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdThree,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionIdThree,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount - (expectedBorrowedAmountSecondExit + accrualsSecondExit),
            expectedBorrowedAmount: expectedBorrowedAmountSecondExit + accrualsSecondExit
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForDown(borrowAmount, loanDuration, _5p)
        });
        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitExitRecipientNewEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        positionIdOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionIdTwo = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        positionIdThree = revolvingCreditLineInstance.deposit(_7p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(timeDelta);

        uint256 expectedBorrowedAmountFirstExit = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).div(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _6p),
                RAY
            );
        uint256 accrualsFirstExit = accrualsForDown(borrowAmount, timeDelta, _5p);

        accrualsInterest = accrualsForDown(accrualsFirstExit, loanDuration - timeDelta, _6p);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);
        uint256 exitFeesOne = getExitFee(
            expectedBorrowedAmountFirstExit + accrualsFirstExit - accrualsInterest + (depositAmount - borrowAmount),
            loanDuration - timeDelta
        );
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdOne,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: depositAmount - borrowAmount,
                expectedBorrowedAmountToExit: borrowAmount,
                expectedReceivedAmount: expectedBorrowedAmountFirstExit +
                    accrualsFirstExit -
                    accrualsInterest +
                    (depositAmount - borrowAmount) -
                    exitFeesOne,
                expectedExitFees: exitFeesOne,
                entries: entries
            });

            exitFees += exitFeesOne;
        }
        skip(timeDelta);
        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdTwo, type(uint256).max);

        expectedBorrowedAmountSecondExit = (expectedBorrowedAmountFirstExit +
            accrualsFirstExit +
            accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, loanDuration - 2 * timeDelta, _6p))
            .div(RAY + accrualsForDown(RAY, loanDuration - 2 * timeDelta, _7p), RAY);
        accrualsSecondExit = accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, timeDelta, _6p);

        accrualsInterest = accrualsForDown(accrualsSecondExit, loanDuration - 2 * timeDelta, _7p);

        {
            uint256 exitFeesTwo = getExitFee(
                expectedBorrowedAmountSecondExit +
                    accrualsSecondExit -
                    accrualsInterest +
                    (depositAmount - expectedBorrowedAmountFirstExit - accrualsFirstExit),
                loanDuration - 2 * timeDelta
            );
            Vm.Log[] memory entries = vm.getRecordedLogs();
            uint256 unborrowed = (depositAmount - expectedBorrowedAmountFirstExit - accrualsFirstExit);
            assertExitedEventApprox({
                eventIndex: 3,
                expectedPositionId: positionIdTwo,
                expectedIsFullyExited: true,
                expectedUnborrowedAmount: unborrowed,
                expectedBorrowedAmountToExit: expectedBorrowedAmountFirstExit + accrualsFirstExit,
                expectedReceivedAmount: expectedBorrowedAmountSecondExit +
                    accrualsSecondExit -
                    accrualsInterest +
                    unborrowed -
                    exitFeesTwo,
                expectedExitFees: exitFeesTwo,
                entries: entries
            });

            exitFees += exitFeesTwo;
        }

        assertTickStateMultiCycle({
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
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmountFirstExit + accrualsFirstExit, loanDuration - timeDelta, _6p)
                        .div(depositAmount, RAY),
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
            rate: _6p
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(
                        expectedBorrowedAmountSecondExit + accrualsSecondExit,
                        loanDuration - 2 * timeDelta,
                        _7p
                    ).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: expectedBorrowedAmountSecondExit + accrualsSecondExit,
                    available: depositAmount - expectedBorrowedAmountSecondExit - accrualsSecondExit,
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
            rate: _7p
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
            positionId: positionIdOne,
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
            positionId: positionIdTwo,
            expectedOwner: address(0)
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _7p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdThree,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionIdThree,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount - (expectedBorrowedAmountSecondExit + accrualsSecondExit),
            expectedBorrowedAmount: expectedBorrowedAmountSecondExit + accrualsSecondExit
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount + minDepositAmount,
            expectedTotalToBeRepaid: borrowAmount +
                minDepositAmount +
                accrualsForDown(borrowAmount + minDepositAmount, loanDuration, _5p)
        });
        borrowFees = (minDepositAmount + borrowAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitPreviouslyDetachedPosition(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration);
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionIdOne);
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);
        skip(timeDelta);
        realizedAccruals = accrualsForDown(borrowAmount, timeDelta, _5p);

        expectedBorrowedAmount = (borrowAmount + accrualsForDown(borrowAmount, loanDuration - timeDelta, _5p)).divUp(
            RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
            RAY
        );

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee(
            expectedBorrowedAmount +
                realizedAccruals -
                accrualsInterest +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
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
            expectedUnborrowedAmount: accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedBorrowedAmountToExit: borrowAmount,
            expectedReceivedAmount: expectedBorrowedAmount +
                realizedAccruals -
                accrualsInterest -
                exitFees +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate),
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 2,
                creationTimestamp: 1 + loanDuration,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderOne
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
            positionId: positionIdExit,
            expectedOwner: address(0)
        });

        uint256 yieldFactorFirstLoan = RAY +
            accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY);
        uint256 expectedDetachAdjustedAmount = (borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate)).divUp(yieldFactorFirstLoan, RAY);

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(expectedDetachAdjustedAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 3,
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
                    positionsCount: 1,
                    toBeAdjusted: depositAmount *
                        2 +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
                    available: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)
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

        borrowFees = (2 * borrowAmount).mulUp(borrowingFeesRate);
        interestFees = accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertFees({
            expectedTotalfeesInPool: interestFees + exitFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    // TODO test exit partially matched base and new epochs positions
    function testPartialExitFullyBorrowedBaseEpochPosition(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 10, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount / 2, timeDelta, _5p);

        expectedBorrowedAmount = (depositAmount / 2 + accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p))
            .divUp(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY);

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount / 2, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee((expectedBorrowedAmount + realizedAccruals - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, depositAmount / 2);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdExit,
            expectedOwner: lenderOne
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount / 2,
                    borrowed: depositAmount / 2,
                    available: 0,
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 1,
                    toBeAdjusted: depositAmount *
                        2 +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
                    available: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount,
            expectedTotalToBeRepaid: depositAmount + accrualsForUp(depositAmount, loanDuration, _5p)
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

        assertFees({
            expectedTotalfeesInPool: exitFees + (depositAmount).mulUp(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialExitDetachedBaseEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionIdOne);

        realizedAccruals = accrualsForDown(borrowAmount / 2, timeDelta, _5p);

        expectedBorrowedAmount = (borrowAmount / 2 + accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _5p))
            .divUp(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY);

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount / 2, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee((expectedBorrowedAmount + realizedAccruals - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, borrowAmount / 2);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: borrowAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderOne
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
            positionId: positionIdExit,
            expectedOwner: lenderOne
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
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
                    positionsCount: 1,
                    toBeAdjusted: depositAmount *
                        2 +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
                    available: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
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

        borrowFees = borrowAmount.mulUp(borrowingFeesRate);
        withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialExitFullyBorrowedNewEpochPosition(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        positionIdExit = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);
        skip(timeDelta);

        realizedAccruals = accrualsForDown(depositAmount / 2, timeDelta, _5p);

        expectedBorrowedAmount = (depositAmount / 2 + accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _5p))
            .divUp(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY);

        accrualsInterest = accrualsForDown(
            accrualsForDown(depositAmount / 2, timeDelta, _5p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee((expectedBorrowedAmount + realizedAccruals - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, depositAmount / 2);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount * 2,
                rate: _5p,
                epochId: 2,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdBuyer,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdExit,
            expectedOwner: lenderOne
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 3,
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
                    positionsCount: 2,
                    toBeAdjusted: depositAmount /
                        2 +
                        accrualsForDown(depositAmount / 2, loanDuration, _5p) +
                        depositAmount *
                        2 +
                        accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p),
                    available: depositAmount * 2 - expectedBorrowedAmount - realizedAccruals,
                    borrowed: expectedBorrowedAmount + realizedAccruals + depositAmount / 2,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount + depositAmount,
            expectedTotalToBeRepaid: minDepositAmount +
                depositAmount +
                accrualsForUp(minDepositAmount + depositAmount, loanDuration, _5p)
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

        borrowFees = (minDepositAmount + depositAmount).mulUp(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPartialExitDetachedNewEpochPosition(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 4, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount * 2, depositAmount - minDepositAmount);
        timeDelta = bound(timeDelta, 10, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_6p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        positionIdExit = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderTwo, lenderTwo);
        positionIdBuyer = revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionIdExit);

        expectedBorrowedAmount = (accrualsForDown(borrowAmount / 2, loanDuration - timeDelta, _6p) + borrowAmount / 2)
            .div(RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p), RAY);

        realizedAccruals = accrualsForDown(borrowAmount / 2, timeDelta, _6p);

        accrualsInterest = accrualsForDown(
            accrualsForDown(borrowAmount / 2, timeDelta, _6p),
            loanDuration - timeDelta,
            _5p
        );

        exitFees = getExitFee((expectedBorrowedAmount + realizedAccruals - accrualsInterest), loanDuration - timeDelta);

        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.exit(positionIdExit, borrowAmount / 2);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: positionIdExit,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: borrowAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterest - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertPositionGetters({
            positionId: positionIdBuyer,
            expectedCurrentValue: depositAmount * 2,
            expectedUnborrowedAmount: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
            expectedBorrowedAmount: expectedBorrowedAmount + realizedAccruals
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
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _6p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount / 2,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _6p) / 2
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionIdExit,
            expectedOwner: lenderOne
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(expectedBorrowedAmount + realizedAccruals, loanDuration - timeDelta, _5p).divDown(
                        2 * depositAmount,
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: expectedBorrowedAmount + realizedAccruals,
                    available: depositAmount * 2 - (expectedBorrowedAmount + realizedAccruals),
                    adjustedOptedOut: 0
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    positionsCount: 0,
                    toBeAdjusted: 0,
                    available: 0,
                    borrowed: 0,
                    optedOut: 0,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({positionsCount: 0, toBeAdjusted: 0, borrowed: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount + borrowAmount,
            expectedTotalToBeRepaid: minDepositAmount +
                borrowAmount +
                accrualsForUp(minDepositAmount + borrowAmount, loanDuration, _6p)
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

        borrowFees = (minDepositAmount + borrowAmount).mulUp(borrowingFeesRate);

        withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertFees({
            expectedTotalfeesInPool: exitFees + borrowFees + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
