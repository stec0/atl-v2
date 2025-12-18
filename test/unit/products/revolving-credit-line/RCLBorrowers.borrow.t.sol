// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../mocks/FreeERC20.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLBorrowerBorrowTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 _toleratedImprecision;
    uint256 expectedBorrowOneFees;
    uint256 expectedBorrowTwoFees;
    uint256 expectedBorrowFees;
    uint256 expectedBorrowThreeFees;

    function getToleratedImprecision() internal view virtual override returns (uint256) {
        return _toleratedImprecision;
    }

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLBorrowerBorrowTest contract');

        vm.mockCall(
            address(revolvingCreditLineInstance),
            abi.encodeWithSelector(IPool.CUSTODIAN.selector),
            abi.encode(revolvingCreditLineInstance.CUSTODIAN())
        );

        _toleratedImprecision = toleratedImprecision;
    }

    function testBorrowUnauthorizedBorrowerRevert() public {
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_BORROWER.selector);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
    }

    function testBorrowPoolPhaseNotOpenRevert() public {
        vm.prank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        setPhase(DataTypes.PoolPhase.CLOSED);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
    }

    function testBorrowAfterMaturityRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        skip(loanDuration + 1);
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_MATURITY_PASSED.selector);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
    }

    function testBorrowExceedsMaxBorrowableAmountThroughFurtherBorrowRevert(
        uint256 depositAmount,
        uint256 firstBorrow,
        uint256 secondBorrow
    ) public {
        firstBorrow = bound(firstBorrow, minDepositAmount, maxBorrowableAmount - minDepositAmount);
        secondBorrow = bound(secondBorrow, maxBorrowableAmount - firstBorrow + 1, HUNDRED_BILLION);
        depositAmount = bound(depositAmount, firstBorrow, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, firstBorrow);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_EXCEEDS_MAX.selector);
        revolvingCreditLineInstance.borrow(borrower, secondBorrow);
    }

    function testBorrowExceedsMaxBorrowableAmountRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_AMOUNT_EXCEEDS_MAX.selector);
        revolvingCreditLineInstance.borrow(borrower, maxBorrowableAmount + 1);
    }

    function testBorrowAmountTooLow(uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, 0, minDepositAmount - 1);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_BORROW_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
    }

    function testBorrowUnauthorizedRecipientRevert() public {
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_REPAYER.selector);
        revolvingCreditLineInstance.borrow(lenderOne, minDepositAmount);
    }

    function testBorrowNotEnoughLiquidityRevert(uint256 borrowAmount, uint256 depositAmount) public {
        borrowAmount = bound(borrowAmount, minDepositAmount + 1, maxBorrowableAmount);
        depositAmount = bound(depositAmount, minDepositAmount, borrowAmount - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_NO_LIQUIDITY.selector);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
    }

    function testBorrowSingleTickBaseEpoch(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minDepositAmount, maxBorrowableAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        expectedBorrowFees = borrowAmount.mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - expectedBorrowFees, expectedBorrowFees, borrower);
        vm.prank(borrower, borrower);
        vm.recordLogs();

        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertERC20Transfer({
            eventIndex: 3,
            from: custodian,
            to: rclAddress,
            expectedAmount: borrowAmount,
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 5,
            from: rclAddress,
            to: borrower,
            expectedAmount: borrowAmount - expectedBorrowFees,
            entries: entries
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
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
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount,
                    available: depositAmount - borrowAmount,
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
            positionId: positionId,
            expectedOwner: lenderOne
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount + accrualsForUp(borrowAmount, loanDuration, _5p)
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

        assertFees({
            expectedTotalfeesInPool: expectedBorrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowMultipleTicksBaseEpochs(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, depositAmount + minDepositAmount, depositAmount * 2);
        timeDelta = bound(timeDelta, 1, loanDuration);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, 365 days);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        uint256 positionTwo = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        expectedBorrowFees = borrowAmount.mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_10p, borrowAmount - depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - expectedBorrowFees, expectedBorrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertFees({
            expectedTotalfeesInPool: expectedBorrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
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
        uint256 borrowedSecondTick = borrowAmount - depositAmount;
        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount - depositAmount, loanDuration, _10p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount - depositAmount,
                    available: depositAmount - borrowedSecondTick,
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

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowAmount,
            expectedTotalToBeRepaid: borrowAmount +
                accrualsForUp(depositAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount - depositAmount, loanDuration, _10p)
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
                rate: _10p,
                epochId: 0,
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
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount,
            expectedUnborrowedAmount: depositAmount - borrowedSecondTick,
            expectedBorrowedAmount: borrowAmount - depositAmount
        });

        skip(timeDelta);

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount + accrualsForUp(depositAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount + accrualsForDown(borrowAmount - depositAmount, timeDelta, _10p),
            expectedUnborrowedAmount: depositAmount - borrowedSecondTick,
            expectedBorrowedAmount: borrowAmount - depositAmount
        });

        skip(loanDuration - timeDelta + timeDeltaIntoLateRepay);

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount - depositAmount, loanDuration, _10p) +
                accrualsForDown(borrowAmount - depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate),
            expectedUnborrowedAmount: depositAmount - borrowedSecondTick,
            expectedBorrowedAmount: borrowAmount - depositAmount
        });
    }

    function testBorrowMultipleTicksNewEpochBaseEpoch(uint256 depositTwo, uint256 borrowOne, uint256 timeDelta) public {
        timeDelta = bound(timeDelta, 1, loanDuration);

        borrowOne = bound(borrowOne, minDepositAmount, maxBorrowableAmount / 10);
        uint256 depositOne = borrowOne;
        depositTwo = bound(depositTwo, minDepositAmount, maxBorrowableAmount - 2 * depositOne);
        uint256 borrowTwo = depositOne + depositTwo;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositOne, lenderOne);

        expectedBorrowOneFees = borrowOne.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowOne);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowOne - expectedBorrowOneFees, expectedBorrowOneFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);

        expectedBorrowTwoFees = borrowTwo.mulUp(borrowingFeesRate);

        // Further Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositTwo);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_10p, depositOne);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowTwo - expectedBorrowTwoFees, expectedBorrowTwoFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);

        assertFees({
            expectedTotalfeesInPool: expectedBorrowOneFees + expectedBorrowTwoFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertCurrentLoan({
            expectedCurrentLoanId: 1,
            expectedCurrentLoanMaturity: block.timestamp + loanDuration,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(borrowOne, loanDuration, _5p).divDown(depositOne, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositOne,
                    borrowed: borrowOne,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositTwo + accrualsForDown(depositTwo, loanDuration, _5p),
                    borrowed: depositTwo,
                    available: 0,
                    optedOut: 0,
                    positionsCount: 1,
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
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: depositTwo,
            expectedAccruals: accrualsForDown(depositTwo, loanDuration, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositTwo,
            expectedIsBaseEpoch: false
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositOne, loanDuration, _10p).divDown(depositOne, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositOne,
                    borrowed: depositOne,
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
            rate: _10p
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

        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositOne,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: depositOne,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositTwo,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositTwo
        });

        skip(timeDelta);
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: depositOne + accrualsForUp(depositOne, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: depositOne + accrualsForUp(depositOne, timeDelta, _10p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositTwo + accrualsForUp(depositTwo, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositTwo
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowOne + borrowTwo,
            expectedTotalToBeRepaid: borrowOne +
                borrowTwo +
                accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(depositTwo, loanDuration, _5p) +
                accrualsForUp(borrowTwo - depositTwo, loanDuration, _10p)
        });
    }

    function testSingleTickFurtherBorrowWithinBaseEpoch(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 3, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 3);
        timeDelta = bound(timeDelta, 0, loanDuration - loanDuration / 100);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        expectedBorrowFees = borrowAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - expectedBorrowFees, expectedBorrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        // Further Borrow
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - expectedBorrowFees, expectedBorrowFees, borrower);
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
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: borrowAmount * 2,
                    available: depositAmount - borrowAmount * 2,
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

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForUp(borrowAmount, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount - 2 * borrowAmount,
            expectedBorrowedAmount: 2 * borrowAmount
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: 2 * borrowAmount,
            expectedTotalToBeRepaid: 2 *
                borrowAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmount, loanDuration - timeDelta, _5p)
        });

        assertFees({
            expectedTotalfeesInPool: 2 * expectedBorrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testSingleTickFurtherBorrowBaseEpochToNewEpoch(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne / 2);
        depositTwo = bound(depositTwo, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowTwo = bound(borrowTwo, depositOne - borrowOne + minDepositAmount, depositTwo + depositOne - borrowOne);
        timeDelta = bound(timeDelta, 0, loanDuration - loanDuration / 100);

        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        expectedBorrowOneFees = borrowOne.mulUp(borrowingFeesRate);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);

        vm.stopPrank();

        uint256 positionOne = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowOne);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowOne - expectedBorrowOneFees, expectedBorrowOneFees, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowOne);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);

        expectedBorrowTwoFees = borrowTwo.mulUp(borrowingFeesRate);
        // Further Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowTwo);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowTwo - expectedBorrowTwoFees, expectedBorrowTwoFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);
        assertFees({
            expectedTotalfeesInPool: expectedBorrowOneFees + expectedBorrowTwoFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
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
                yieldFactor: RAY +
                    accrualsForDown(borrowOne, loanDuration, _5p).divDown(depositOne, RAY) +
                    accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).divDown(depositOne, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositOne,
                    borrowed: depositOne,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositTwo +
                        accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p),
                    borrowed: borrowTwo - (depositOne - borrowOne),
                    available: depositTwo - (borrowTwo - (depositOne - borrowOne)),
                    optedOut: 0,
                    positionsCount: 1,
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
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: borrowTwo - (depositOne - borrowOne),
            expectedAccruals: accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositTwo,
            expectedIsBaseEpoch: false
        });

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositOne + accrualsForUp(borrowOne, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositOne,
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

        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositTwo,
            expectedUnborrowedAmount: depositTwo - (borrowTwo - (depositOne - borrowOne)),
            expectedBorrowedAmount: borrowTwo - (depositOne - borrowOne)
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionTwo,
            expectedOwner: lenderOne
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowOne + borrowTwo,
            expectedTotalToBeRepaid: borrowOne +
                borrowTwo +
                accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p)
        });
    }

    function testSingleTickFurtherBorrowWithinNewEpoch(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 borrowOne,
        uint256 borrowTwo,
        uint256 borrowThree,
        uint256 timeDelta
    ) public {
        depositOne = bound(depositOne, minDepositAmount * 2, maxBorrowableAmount / 4);
        borrowOne = bound(borrowOne, minDepositAmount, depositOne / 2);
        depositTwo = bound(depositTwo, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowTwo = bound(
            borrowTwo,
            depositOne - borrowOne + minDepositAmount,
            depositTwo / 2 + depositOne - borrowOne
        );
        borrowThree = bound(borrowThree, minDepositAmount, depositTwo - (borrowTwo - (depositOne - borrowOne)));
        timeDelta = bound(timeDelta, 1, loanDuration / 3);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionOne = revolvingCreditLineInstance.deposit(_5p, depositOne, lenderOne);
        expectedBorrowOneFees = borrowOne.mulUp(borrowingFeesRate);
        {
            // Borrow
            vm.expectEmit(false, false, false, true);
            emit TickBorrowed(_5p, borrowOne);
            vm.expectEmit(false, false, false, true);
            emit Borrowed(borrowOne - expectedBorrowOneFees, expectedBorrowOneFees, borrower);
            vm.prank(borrower, borrower);
            revolvingCreditLineInstance.borrow(borrower, borrowOne);
        }
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = revolvingCreditLineInstance.deposit(_5p, depositTwo, lenderOne);

        expectedBorrowTwoFees = borrowTwo.mulUp(borrowingFeesRate);

        // Further Borrow base epoch -> new epoch
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowTwo);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowTwo - expectedBorrowTwoFees, expectedBorrowTwoFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowTwo);

        assertFees({
            expectedTotalfeesInPool: expectedBorrowOneFees + expectedBorrowTwoFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        expectedBorrowThreeFees = borrowThree.mulUp(borrowingFeesRate);

        // Further Borrow new epoch -> new epoch
        skip(timeDelta);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowThree);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowThree - expectedBorrowThreeFees, expectedBorrowThreeFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowThree);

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
                    accrualsForDown(borrowOne, loanDuration, _5p).divDown(depositOne, RAY) +
                    accrualsForDown(depositOne - borrowOne, loanDuration - timeDelta, _5p).divDown(depositOne, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositOne,
                    borrowed: depositOne,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositTwo +
                        accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p) +
                        accrualsForDown(borrowThree, loanDuration - 2 * timeDelta, _5p),
                    borrowed: borrowTwo - (depositOne - borrowOne) + borrowThree,
                    available: depositTwo - (borrowTwo - (depositOne - borrowOne) + borrowThree),
                    optedOut: 0,
                    positionsCount: 1,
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
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: borrowTwo - (depositOne - borrowOne) + borrowThree,
            expectedAccruals: accrualsForDown(borrowTwo - (depositOne - borrowOne), loanDuration - timeDelta, _5p) +
                accrualsForDown(borrowThree, loanDuration - 2 * timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositTwo,
            expectedIsBaseEpoch: false
        });

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositOne +
                accrualsForUp(borrowOne, 2 * timeDelta, _5p) +
                accrualsForUp(depositOne - borrowOne, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositOne
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositOne,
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

        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositTwo + accrualsForUp(borrowTwo - (depositOne - borrowOne), timeDelta, _5p),
            expectedUnborrowedAmount: depositTwo - (borrowTwo - (depositOne - borrowOne) + borrowThree),
            expectedBorrowedAmount: borrowTwo - (depositOne - borrowOne) + borrowThree
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositTwo,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionTwo,
            expectedOwner: lenderOne
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowOne + borrowTwo + borrowThree,
            expectedTotalToBeRepaid: borrowOne +
                borrowTwo +
                borrowThree +
                accrualsForUp(borrowOne, loanDuration, _5p) +
                accrualsForUp(borrowTwo, loanDuration - timeDelta, _5p) +
                accrualsForUp(borrowThree, loanDuration - 2 * timeDelta, _5p)
        });
    }

    function testSingleTickFurtherBorrowNewEpochToOtherNewEpoch(
        uint256 depositAmountNewEpochOne,
        uint256 furtherBorrowOne,
        uint256 depositAmountNewEpochTwo,
        uint256 furtherBorrowTwo,
        uint256 timeDelta
    ) public {
        depositAmountNewEpochOne = bound(depositAmountNewEpochOne, minDepositAmount * 2, maxBorrowableAmount / 4);
        furtherBorrowOne = bound(
            furtherBorrowOne,
            minDepositAmount,
            depositAmountNewEpochOne - depositAmountNewEpochOne / 10
        );
        depositAmountNewEpochTwo = bound(depositAmountNewEpochTwo, minDepositAmount * 2, maxBorrowableAmount / 4);
        furtherBorrowTwo = bound(
            furtherBorrowTwo,
            depositAmountNewEpochOne - furtherBorrowOne + minDepositAmount,
            depositAmountNewEpochOne - furtherBorrowOne + depositAmountNewEpochTwo / 2
        );
        timeDelta = bound(timeDelta, 1, loanDuration / 4);

        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionOne = revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        {
            expectedBorrowOneFees = minDepositAmount.mulUp(borrowingFeesRate);

            // Borrow
            vm.expectEmit(false, false, false, true);
            emit TickBorrowed(_5p, minDepositAmount);
            vm.expectEmit(false, false, false, true);
            emit Borrowed(minDepositAmount - expectedBorrowOneFees, expectedBorrowOneFees, borrower);

            vm.prank(borrower, borrower);
            revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        }
        // Setup follow up
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        uint256 positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmountNewEpochOne, lenderOne);

        expectedBorrowTwoFees = furtherBorrowOne.mulUp(borrowingFeesRate);
        // Further Borrow base epoch -> new epoch
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, furtherBorrowOne);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(furtherBorrowOne - expectedBorrowTwoFees, expectedBorrowTwoFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, furtherBorrowOne);

        // Setup follow up
        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        uint256 positionThree = revolvingCreditLineInstance.deposit(_5p, depositAmountNewEpochTwo, lenderOne);

        expectedBorrowThreeFees = furtherBorrowTwo.mulUp(borrowingFeesRate);
        // Further Borrow new epoch -> other new epoch
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, furtherBorrowTwo);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(furtherBorrowTwo - expectedBorrowThreeFees, expectedBorrowThreeFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, furtherBorrowTwo);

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
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 3,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmountNewEpochOne +
                        depositAmountNewEpochTwo +
                        accrualsForDown(furtherBorrowOne, loanDuration - timeDelta, _5p) +
                        accrualsForDown(furtherBorrowTwo, loanDuration - 2 * timeDelta, _5p),
                    borrowed: furtherBorrowOne + furtherBorrowTwo,
                    available: depositAmountNewEpochOne +
                        depositAmountNewEpochTwo -
                        furtherBorrowOne -
                        furtherBorrowTwo,
                    optedOut: 0,
                    positionsCount: 2,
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
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: depositAmountNewEpochOne,
            expectedAccruals: accrualsForDown(furtherBorrowOne, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositAmountNewEpochOne - furtherBorrowOne, loanDuration - 2 * timeDelta, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmountNewEpochOne,
            expectedIsBaseEpoch: false
        });
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 2,
            expectedBorrowed: furtherBorrowTwo - (depositAmountNewEpochOne - furtherBorrowOne),
            expectedAccruals: accrualsForDown(
                furtherBorrowTwo - (depositAmountNewEpochOne - furtherBorrowOne),
                loanDuration - 2 * timeDelta,
                _5p
            ),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmountNewEpochTwo,
            expectedIsBaseEpoch: false
        });

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: minDepositAmount + accrualsForUp(minDepositAmount, 2 * timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: minDepositAmount
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: minDepositAmount,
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

        assertPositionGetters({
            positionId: positionTwo,
            expectedCurrentValue: depositAmountNewEpochOne + accrualsForDown(furtherBorrowOne, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmountNewEpochOne
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmountNewEpochOne,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + timeDelta,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionTwo,
            expectedOwner: lenderOne
        });

        assertPositionGetters({
            positionId: positionThree,
            expectedCurrentValue: depositAmountNewEpochTwo,
            expectedUnborrowedAmount: depositAmountNewEpochTwo -
                (furtherBorrowTwo - (depositAmountNewEpochOne - furtherBorrowOne)),
            expectedBorrowedAmount: furtherBorrowTwo - (depositAmountNewEpochOne - furtherBorrowOne)
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmountNewEpochTwo,
                rate: _5p,
                epochId: 2,
                creationTimestamp: 1 + 2 * timeDelta,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionThree,
            expectedOwner: lenderOne
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount + furtherBorrowOne + furtherBorrowTwo,
            expectedTotalToBeRepaid: minDepositAmount +
                furtherBorrowOne +
                furtherBorrowTwo +
                accrualsForUp(minDepositAmount, loanDuration, _5p) +
                accrualsForUp(furtherBorrowOne, loanDuration - timeDelta, _5p) +
                accrualsForUp(furtherBorrowTwo, loanDuration - 2 * timeDelta, _5p)
        });
    }

    function testBorrowCompoundedInterestsAndEmptyBaseEpochEpochDoesNotIncrement(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        uint256 borrowFeesBorrowOne = depositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount - borrowFeesBorrowOne, borrowFeesBorrowOne, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        // Repay
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        // Borrow including interests
        uint256 expectedYieldNetFees = accrualsForDown(depositAmount, loanDuration, _5p) -
            accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate);

        uint256 borrowFeesBorrowTwo = (depositAmount + expectedYieldNetFees).mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount + expectedYieldNetFees);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount + expectedYieldNetFees - borrowFeesBorrowTwo, borrowFeesBorrowTwo, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount + expectedYieldNetFees);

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

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    expectedYieldNetFees.divDown(depositAmount, RAY) +
                    accrualsForDown(depositAmount + expectedYieldNetFees, loanDuration, _5p).divDown(
                        depositAmount,
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount + expectedYieldNetFees,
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

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount + expectedYieldNetFees,
            expectedTotalToBeRepaid: depositAmount +
                expectedYieldNetFees +
                accrualsForUp(depositAmount + expectedYieldNetFees, loanDuration, _5p)
        });

        assertFees({
            expectedTotalfeesInPool: borrowFeesBorrowOne +
                borrowFeesBorrowTwo +
                accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowCompoundedInterestsWithNewEpochs(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        // Setup follow up
        revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);
        // Repay
        skip(loanDuration);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        uint256 expectedYieldNetFees = accrualsForDown(depositAmount, loanDuration, _5p) -
            accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate);
        uint256 borrowedAmount = depositAmount + depositAmount / 2 + expectedYieldNetFees;

        expectedBorrowFees = borrowedAmount.mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowedAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowedAmount - expectedBorrowFees, expectedBorrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowedAmount);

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

        assertFees({
            expectedTotalfeesInPool: expectedBorrowFees +
                depositAmount.mulUp(borrowingFeesRate) +
                accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 2,
            expectedPrecedingLoanId: 1,
            expectedDeposited: depositAmount / 2,
            expectedIsBaseEpoch: true
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    expectedYieldNetFees.divDown(depositAmount, RAY) +
                    accrualsForDown(borrowedAmount, loanDuration, _5p).divDown(
                        depositAmount +
                            (depositAmount / 2).divUp(RAY + expectedYieldNetFees.divDown(depositAmount, RAY), RAY),
                        RAY
                    ),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount +
                        (depositAmount / 2).divDown(RAY + expectedYieldNetFees.divDown(depositAmount, RAY), RAY),
                    borrowed: borrowedAmount,
                    available: 0,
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
            rate: _5p
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: borrowedAmount,
            expectedTotalToBeRepaid: borrowedAmount + accrualsForUp(borrowedAmount, loanDuration, _5p)
        });
    }

    function testFurtherBorrowBaseEpochOptedOutPosition(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, minDepositAmount * 3, maxBorrowableAmount / 2);
        timeDelta = bound(timeDelta, 0, loanDuration / 2);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount / 3);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(timeDelta);

        uint256 borrowFees = (depositAmount / 3).mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount / 3);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount / 3 - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount / 3);

        assertFees({
            expectedTotalfeesInPool: borrowFees * 2,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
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

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(depositAmount / 3, loanDuration, _5p).divDown(depositAmount, RAY) +
                    accrualsForDown(depositAmount / 3, loanDuration - timeDelta, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 1,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: (depositAmount / 3) * 2,
                    available: depositAmount / 3,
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
            expectedCurrentValue: depositAmount + accrualsForDown(depositAmount / 3, timeDelta, _5p),
            expectedUnborrowedAmount: depositAmount / 3,
            expectedBorrowedAmount: (2 * depositAmount) / 3
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: (depositAmount / 3) * 2,
            expectedTotalToBeRepaid: (depositAmount / 3) *
                2 +
                accrualsForUp((depositAmount / 3), loanDuration, _5p) +
                accrualsForUp((depositAmount / 3), loanDuration - timeDelta, _5p)
        });
    }

    function testFurtherBorrowNewEpochOptedOutPosition(uint256 timeDelta, uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 3, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, 1, loanDuration / 3);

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
        // make another deposit so that the opted out position is not the full new epoch
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.optOut(positionId);
        skip(timeDelta);

        uint256 borrowFees = depositAmount.mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        assertFees({
            expectedTotalfeesInPool: borrowFees * 3,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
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
            expectedPositionsCount: 2,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 2 * depositAmount,
            expectedAccruals: accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) +
                accrualsForDown(depositAmount, loanDuration - timeDelta * 2, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount * 2,
            expectedIsBaseEpoch: false
        });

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
                    toBeAdjusted: depositAmount *
                        2 +
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) +
                        accrualsForDown(depositAmount, loanDuration - timeDelta * 2, _5p),
                    borrowed: depositAmount * 2,
                    available: 0,
                    optedOut: depositAmount,
                    positionsCount: 2,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForUp(depositAmount / 2, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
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

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: depositAmount * 3,
            expectedTotalToBeRepaid: depositAmount *
                3 +
                accrualsForUp(depositAmount, loanDuration, _5p) +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
                accrualsForUp(depositAmount, loanDuration - timeDelta * 2, _5p)
        });
    }

    function testBorrowMultiplePositionsSameNewEpoch(
        uint256 depositAmountNewEpoch,
        uint256 borrowAmountNewEpoch
    ) public {
        depositAmountNewEpoch = bound(
            depositAmountNewEpoch,
            minDepositAmount,
            maxBorrowableAmount / 2 - minDepositAmount
        );
        borrowAmountNewEpoch = bound(borrowAmountNewEpoch, minDepositAmount, 2 * depositAmountNewEpoch);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        uint256 borrowFeesBorrowOne = minDepositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, minDepositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(minDepositAmount - borrowFeesBorrowOne, borrowFeesBorrowOne, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        // Setup follow up
        uint256 positionOne = revolvingCreditLineInstance.deposit(_5p, depositAmountNewEpoch, lenderOne);
        uint256 positionTwo = revolvingCreditLineInstance.deposit(_5p, depositAmountNewEpoch, lenderOne);

        uint256 borrowFeesBorrowTwo = borrowAmountNewEpoch.mulUp(borrowingFeesRate);

        skip(loanDuration / 2);
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, borrowAmountNewEpoch);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmountNewEpoch - borrowFeesBorrowTwo, borrowFeesBorrowTwo, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmountNewEpoch);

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
                yieldFactor: RAY + accrualsForDown(minDepositAmount, loanDuration, _5p).divDown(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: minDepositAmount,
                    borrowed: minDepositAmount,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmountNewEpoch *
                        2 +
                        accrualsForDown(borrowAmountNewEpoch, loanDuration / 2, _5p),
                    borrowed: borrowAmountNewEpoch,
                    available: depositAmountNewEpoch * 2 - borrowAmountNewEpoch,
                    optedOut: 0,
                    positionsCount: 2,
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
        assertEpochState({
            expectedPositionsCount: 2,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: borrowAmountNewEpoch,
            expectedAccruals: accrualsForDown(borrowAmountNewEpoch, loanDuration / 2, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmountNewEpoch * 2,
            expectedIsBaseEpoch: false
        });

        assertPositionGetters({
            positionId: positionOne,
            expectedCurrentValue: depositAmountNewEpoch,
            expectedUnborrowedAmount: depositAmountNewEpoch - borrowAmountNewEpoch / 2,
            expectedBorrowedAmount: borrowAmountNewEpoch / 2
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmountNewEpoch,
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
            positionId: positionTwo,
            expectedCurrentValue: depositAmountNewEpoch,
            expectedUnborrowedAmount: depositAmountNewEpoch - borrowAmountNewEpoch / 2,
            expectedBorrowedAmount: borrowAmountNewEpoch / 2
        });

        assertRCLState({
            expectedPhase: DataTypes.PoolPhase.OPEN,
            expectedTotalBorrowed: minDepositAmount + borrowAmountNewEpoch,
            expectedTotalToBeRepaid: minDepositAmount +
                borrowAmountNewEpoch +
                accrualsForUp(minDepositAmount, loanDuration, _5p) +
                accrualsForUp(borrowAmountNewEpoch, loanDuration / 2, _5p)
        });

        assertFees({
            expectedTotalfeesInPool: borrowFeesBorrowOne + borrowFeesBorrowTwo,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testNonStandardPhaseFixPositionCurrentValueBeforeMaturity(
        uint256 depositAmount,
        uint256 timeDelta,
        uint256 timeLockTimeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeDelta = bound(timeDelta, 1, loanDuration / 5);
        timeLockTimeDelta = bound(timeLockTimeDelta, 10 days, loanDuration / 2);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        uint256 borrowFees = depositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(depositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        skip(timeDelta);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount + accrualsForDown(depositAmount, timeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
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
        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, timeLockTimeDelta);
        skip(timeLockTimeDelta);
        revolvingCreditLineInstance.executeTimelock();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _5p) +
                accrualsForDown(depositAmount, timeLockTimeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        skip(loanDuration / 4);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, timeDelta, _5p) +
                accrualsForDown(depositAmount, timeLockTimeDelta, _5p),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });
        assertFees({
            expectedTotalfeesInPool: borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testNonStandardPhaseFixPositionCurrentValueAfterMaturity(
        uint256 depositAmount,
        uint256 timeLockTimeDelta
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount);
        timeLockTimeDelta = bound(timeLockTimeDelta, 10 days, loanDuration / 2);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        uint256 borrowFees = depositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        skip(loanDuration + 1 days);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, 1 days, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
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

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, timeLockTimeDelta);
        skip(timeLockTimeDelta);
        revolvingCreditLineInstance.executeTimelock();

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, 1 days + timeLockTimeDelta, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        skip(loanDuration / 4);

        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, 1 days + timeLockTimeDelta, lateRepaymentFeeRate),
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmount: depositAmount
        });

        assertFees({
            expectedTotalfeesInPool: borrowFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testNonStandardPhaseBorrowRevert(uint256 timeLockTimeDelta) public {
        timeLockTimeDelta = bound(timeLockTimeDelta, 10 days, 365 days);
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        uint256 borrowFees = minDepositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(true, false, false, true);
        emit Borrowed(minDepositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.startNonStandardProcedure(governance, timeLockTimeDelta);
        skip(timeLockTimeDelta);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
    }

    function testPartialBorrowFullBorrowBigAmountSameAccruals(uint256 newMaxBorrowAble) public {
        newMaxBorrowAble = bound(newMaxBorrowAble, minDepositAmount, 100_000_000 * ONE);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.setMaxBorrowableAmount(newMaxBorrowAble);
        vm.stopPrank();

        vm.prank(lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, newMaxBorrowAble, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, newMaxBorrowAble);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 interestFees = accrualsForDown(newMaxBorrowAble, loanDuration, _5p).mulDown(interestFeesRate);

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: newMaxBorrowAble,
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
            expectedCurrentValue: newMaxBorrowAble +
                accrualsForDown(newMaxBorrowAble, loanDuration, _5p) -
                interestFees,
            expectedUnborrowedAmount: newMaxBorrowAble +
                accrualsForDown(newMaxBorrowAble, loanDuration, _5p) -
                interestFees,
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        vm.prank(lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, newMaxBorrowAble * 3, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, newMaxBorrowAble);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: newMaxBorrowAble * 3,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + loanDuration,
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
            expectedCurrentValue: newMaxBorrowAble *
                3 +
                accrualsForDown(newMaxBorrowAble, loanDuration, _5p) -
                interestFees,
            expectedUnborrowedAmount: newMaxBorrowAble *
                3 +
                accrualsForDown(newMaxBorrowAble, loanDuration, _5p) -
                interestFees,
            expectedBorrowedAmount: 0
        });

        uint256 withdrawalFees = (newMaxBorrowAble +
            accrualsForDown(newMaxBorrowAble, loanDuration, _5p) -
            interestFees).mul(withdrawalFeesRate);

        uint256 borrowFees = (2 * newMaxBorrowAble).mul(borrowingFeesRate);

        assertFees({
            expectedTotalfeesInPool: borrowFees + interestFees * 2 + withdrawalFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testSingleBigBorrowVsMultipleSmallBorrowSameAccruals(
        uint256 maxBorrowableAmount,
        uint256 numberOfBorrows
    ) public {
        numberOfBorrows = bound(numberOfBorrows, 1, 100);
        maxBorrowableAmount = bound(maxBorrowableAmount, minDepositAmount * numberOfBorrows, 100_000_000 * ONE);

        _toleratedImprecision = toleratedImprecision * numberOfBorrows;

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        revolvingCreditLineInstance.setMaxBorrowableAmount(maxBorrowableAmount);
        vm.stopPrank();

        vm.prank(lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, maxBorrowableAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, maxBorrowableAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 interestFeesRepayOne = accrualsForDown(maxBorrowableAmount, loanDuration, _5p).mulDown(
            interestFeesRate
        );

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: maxBorrowableAmount,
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
            expectedCurrentValue: maxBorrowableAmount +
                accrualsForDown(maxBorrowableAmount, loanDuration, _5p) -
                interestFeesRepayOne,
            expectedUnborrowedAmount: maxBorrowableAmount +
                accrualsForDown(maxBorrowableAmount, loanDuration, _5p) -
                interestFeesRepayOne,
            expectedBorrowedAmount: 0
        });

        vm.prank(lenderOne);
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        vm.prank(lenderOne);
        positionId = revolvingCreditLineInstance.deposit(_5p, maxBorrowableAmount, lenderOne);

        vm.startPrank(borrower, borrower);
        uint256 borrowFees;
        for (uint256 i = 0; i < numberOfBorrows; i++) {
            borrowFees += (maxBorrowableAmount / numberOfBorrows).mul(borrowingFeesRate);
            revolvingCreditLineInstance.borrow(borrower, maxBorrowableAmount / numberOfBorrows);
        }
        vm.stopPrank();

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 interestFeesRepayTwo = accrualsForDown(maxBorrowableAmount, loanDuration, _5p).mulDown(
            interestFeesRate
        );

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: maxBorrowableAmount,
                rate: _5p,
                epochId: 1,
                creationTimestamp: 1 + loanDuration,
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
            expectedCurrentValue: maxBorrowableAmount +
                accrualsForDown(maxBorrowableAmount, loanDuration, _5p) -
                interestFeesRepayTwo,
            expectedUnborrowedAmount: maxBorrowableAmount +
                accrualsForDown(maxBorrowableAmount, loanDuration, _5p) -
                interestFeesRepayTwo,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: 2 *
                interestFeesRepayOne +
                2 *
                maxBorrowableAmount.mul(borrowingFeesRate) +
                (maxBorrowableAmount + accrualsForDown(maxBorrowableAmount, loanDuration, _5p) - interestFeesRepayOne)
                    .mul(withdrawalFeesRate),
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testPrecedingLoanIdPointsToLastActiveLoanIdForThatTick(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 3);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        uint256 borrowFees = depositAmount.mulUp(borrowingFeesRate);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_10p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        // Borrow
        vm.expectEmit(false, false, false, true);
        emit TickBorrowed(_5p, depositAmount);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);

        skip(loanDuration);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();

        uint256 yieldFactorFirstLoan = RAY +
            (accrualsForDown(depositAmount, loanDuration, _5p) -
                accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate)).divDown(
                    depositAmount,
                    RAY
                );

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: yieldFactorFirstLoan,
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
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
        borrowFees = (2 * depositAmount).mulUp(borrowingFeesRate);

        vm.expectEmit(false, false, false, true);
        emit Borrowed(depositAmount * 2 - borrowFees, borrowFees, borrower);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount * 2);

        assertCurrentLoan({
            expectedCurrentLoanId: 3,
            expectedCurrentLoanMaturity: 1 + loanDuration * 3,
            expectedNonStandardProcedureTimestamp: 0,
            expectedLateRepayTimeDelta: 0,
            expectedLateRepayFeeRate: lateRepaymentFeeRate,
            expectedEarlyRepayTimeDelta: 0,
            expectedInterestFeesRate: 0
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 3,
            expectedPrecedingLoanId: 2,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(depositAmount, loanDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate)).divDown(
                            depositAmount,
                            RAY
                        ) +
                    accrualsForDown(
                        depositAmount +
                            accrualsForDown(depositAmount, loanDuration, _5p) -
                            accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
                        loanDuration,
                        _5p
                    ).divDown(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 3,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _5p) -
                        accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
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
        assertEpochState({
            expectedPositionsCount: 0,
            rate: _10p,
            epochId: 1,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 3,
            expectedPrecedingLoanId: 1,
            expectedDeposited: 0,
            expectedIsBaseEpoch: true
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(depositAmount, loanDuration, _10p) -
                        accrualsForDown(depositAmount, loanDuration, _10p).mulDown(interestFeesRate)).divDown(
                            depositAmount,
                            RAY
                        ) +
                    accrualsForDown(
                        depositAmount -
                            accrualsForDown(depositAmount, loanDuration, _5p) +
                            accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
                        loanDuration,
                        _10p
                    ).divDown(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 3,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount,
                    borrowed: depositAmount -
                        accrualsForDown(depositAmount, loanDuration, _5p) +
                        accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate),
                    available: depositAmount +
                        accrualsForDown(depositAmount, loanDuration, _10p) -
                        accrualsForDown(depositAmount, loanDuration, _10p).mulDown(interestFeesRate) -
                        (depositAmount -
                            accrualsForDown(depositAmount, loanDuration, _5p) +
                            accrualsForDown(depositAmount, loanDuration, _5p).mulDown(interestFeesRate)),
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
    }
}
