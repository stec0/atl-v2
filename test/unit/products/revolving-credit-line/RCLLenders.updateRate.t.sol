// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderUpdateRateTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderUpdateRateTest contract');
    }

    function testUpdateRateNotOwnerRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_OWNER.selector);
        revolvingCreditLineInstance.updateRate(0, _6p);
    }

    function testUpdateRatePoolPhaseNotOpenRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        setPhase(DataTypes.PoolPhase.CLOSED);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.updateRate(0, _6p);
    }

    function testUpdateRateUnauthorizedLenderRevert() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.updateRate(0, _6p);
    }

    function testUpdateRateRateTooLowRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MIN_RATE.selector);
        revolvingCreditLineInstance.updateRate(positionId, _1p);
    }

    function testUpdateRateRateTooHighRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MAX_RATE.selector);
        revolvingCreditLineInstance.updateRate(positionId, _20p);
    }

    function testUpdateRateWrongRateRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_RATE_SPACING.selector);
        revolvingCreditLineInstance.updateRate(positionId, _5p + _1p / 2);
    }

    function testUpdateRateSameBlockRevert() public {
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_TIMELOCK.selector);
        revolvingCreditLineInstance.updateRate(positionId, _6p);
    }

    function testUpdateRateWithActiveBorrowRevert(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_POSITION_BORROWED.selector);
        revolvingCreditLineInstance.updateRate(positionId, _6p);
    }

    function testNonStandardPhaseUpdateRateRevert() public {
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

    function testUpdateRateFreezePeriodRevert(uint256 freezePeriod) public {
        freezePeriod = bound(freezePeriod, loanDuration / 2, loanDuration - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.setFreezePeriod(freezePeriod);
        vm.stopPrank();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, 2 * minDepositAmount, lenderOne);
        skip(loanDuration - freezePeriod + 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_LOAN_IN_ROLLOVER_PERIOD.selector);
        revolvingCreditLineInstance.updateRate(positionId, _10p);
    }

    function testUpdateRateBaseEpochPositionNoBorrow(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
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
                creationTimestamp: block.timestamp,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 0,
            expectedOwner: lenderOne
        });

        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _6p, depositAmount);
        revolvingCreditLineInstance.updateRate(positionId, _6p);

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
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _6p
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _6p,
                epochId: 0,
                creationTimestamp: block.timestamp - 1,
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
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount,
            expectedBorrowedAmount: 0
        });
    }

    function testUpdateRateBaseToBaseEpochsAfterBorrow(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(borrower, borrower);
        skip(loanDuration);
        revolvingCreditLineInstance.repay();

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
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount.mul(expectedYieldFactor, RAY),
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
                creationTimestamp: block.timestamp - loanDuration,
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
            expectedCurrentValue: depositAmount.mul(expectedYieldFactor, RAY),
            expectedUnborrowedAmount: depositAmount.mul(expectedYieldFactor, RAY),
            expectedBorrowedAmount: 0
        });
        uint256 expectedAvailableAmount = depositAmount.mul(expectedYieldFactor, RAY);

        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _6p, expectedAvailableAmount);
        revolvingCreditLineInstance.updateRate(positionId, _6p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: expectedYieldFactor,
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
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: expectedAvailableAmount,
                    borrowed: 0,
                    available: expectedAvailableAmount,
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
            rate: _6p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: expectedAvailableAmount,
                rate: _6p,
                epochId: 0,
                creationTimestamp: block.timestamp - loanDuration,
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
            expectedCurrentValue: expectedAvailableAmount,
            expectedUnborrowedAmount: expectedAvailableAmount,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
                borrowAmount.mulUp(borrowingFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testUpdateRateBaseEpochPositionOfUnborrowedTickToBorrowedTick(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, borrowAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _5p, depositAmount);
        revolvingCreditLineInstance.updateRate(positionId, _5p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(borrowAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: borrowAmount,
                    borrowed: borrowAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount,
                    borrowed: 0,
                    available: depositAmount,
                    optedOut: 0,
                    positionsCount: 1,
                    reconfigured: 0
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
            rate: _6p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: block.timestamp - 1,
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
    }

    function testUpdateRateNewEpochPositionOfBorrowedTickToNewEpochBorrowedTick(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        borrowAmount = bound(borrowAmount, 2 * minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        /// @dev We use divUp(2, 1) instead of deviding by two to avoid rounding down which would cause an error of insufficient funds when borrowing
        revolvingCreditLineInstance.deposit(_5p, borrowAmount.divUp(2, 1), lenderOne);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_6p, borrowAmount.divUp(2, 1), lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _6p, depositAmount);
        revolvingCreditLineInstance.updateRate(positionId, _6p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount.divUp(2, 1), loanDuration, _5p).div(borrowAmount.divUp(2, 1), RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: borrowAmount.divUp(2, 1),
                    borrowed: borrowAmount.divUp(2, 1),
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
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount - borrowAmount.divUp(2, 1), loanDuration, _6p).div(
                        borrowAmount.divUp(2, 1),
                        RAY
                    ),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: borrowAmount.divUp(2, 1),
                    borrowed: borrowAmount.divUp(2, 1),
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount,
                    borrowed: 0,
                    available: depositAmount,
                    optedOut: 0,
                    positionsCount: 1,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _6p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _6p,
                epochId: 1,
                creationTimestamp: block.timestamp - 1,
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
    }

    function testUpdateRateNewEpochPositionOfBorrowedTickToUnborroweTick(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_6p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _6p, depositAmount);
        revolvingCreditLineInstance.updateRate(positionId, _6p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: depositAmount - borrowAmount,
                    adjustedOptedOut: 1,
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
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount * 2,
                    borrowed: 0,
                    available: depositAmount * 2,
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
            rate: _6p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _6p,
                epochId: 0,
                creationTimestamp: block.timestamp - 1,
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
    }

    // @dev : in case of deposit amounts and borrow amounts being too far from on another (ex deposit amount > 10 billions)
    // a slight loss of precision can be observed in detach, which then impacts the update rate amounts
    // this is because of the rounding directions in getPositionRepartition having an important impact on values with different scales
    // limiting the max deposit amount to 1 billion solves the issue here
    function testUpdateRateDetachedPreviousLoanCyclePosition(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, borrowAmount + minDepositAmount, HUNDRED_BILLION / 100);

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
        uint256 yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);
        uint256 positionValue = borrowAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) -
            accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit RateUpdated(positionId, _6p, positionValue);
        revolvingCreditLineInstance.updateRate(positionId, _6p);

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactor,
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

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY,
                loanStartEpochId: 0,
                currentEpochId: 0,
                latestLoanId: 0,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: positionValue,
                    borrowed: 0,
                    available: positionValue,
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
            rate: _6p
        });

        assertFees({
            expectedTotalfeesInPool: accrualsForDown(borrowAmount, loanDuration, _5p).mul(interestFeesRate) +
                borrowAmount.mulUp(borrowingFeesRate) +
                (depositAmount - borrowAmount).mul(withdrawalFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }
}
