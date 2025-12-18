// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';

contract RCLFeesTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    uint256 expectedYieldNetFees;
    uint256 borrowingFees;
    uint256 interestFeesBaseEpoch;
    uint256 interestFees;
    uint256 yieldFactor;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLFeesTest contract');

        /// @dev overwrite default values with new default values for CI
        /// NOTE: Currently other unit tests are not set up to run against fees (default values for fees are zero)
        interestFeesRate = _5p;
        withdrawalFeesRate = _2p;
        exitFeesInflectionThreshold = ONE / 2;
        exitFeesMinRate = _2p;
        exitFeesInflectionRate = _10p;
        exitFeesMaxRate = _20p;
        borrowingFeesRate = _1p;

        feesController = new CentralFeesController(rolesManager);

        // replace default fees controller with new fees controller
        vm.startPrank(governance, governance);

        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        feesController.initializePool(feesControllerConfig, address(revolvingCreditLineInstance));
        revolvingCreditLineInstance.setFeesController(feesController);
        revolvingCreditLineInstance.toggleEarlyRepayEnabled();
        vm.stopPrank();
    }

    function testSimpleDepositFullWithdraw(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        uint256 expectedFees = depositAmount.mulUp(withdrawalFeesRate);

        skip(1);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, type(uint256).max);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 5,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: depositAmount - expectedFees,
            expectedWithdrawalFees: expectedFees,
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
            expectedAmount: depositAmount - expectedFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: expectedFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        // Test
        vm.expectEmit(true, true, true, true);
        emit FeesWithdrawn(expectedFees);
        vm.prank(governance, governance);
        revolvingCreditLineInstance.withdrawFees();

        assertFees({
            expectedTotalfeesInPool: 0,
            expectedTotalFeesAvailable: expectedFees,
            feesController: feesController
        });
    }

    function testDepositPartialWithdraw(uint256 depositAmount, uint256 withdrawAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, HUNDRED_BILLION);
        withdrawAmount = bound(withdrawAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        uint256 expectedFees = withdrawAmount.mul(withdrawalFeesRate);
        skip(1);

        assertFees({expectedTotalfeesInPool: 0, expectedTotalFeesAvailable: 0, feesController: feesController});
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.withdraw(positionId, withdrawAmount);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedAmountToWithdraw: withdrawAmount,
            expectedReceivedAmount: withdrawAmount - expectedFees,
            expectedWithdrawalFees: expectedFees,
            entries: entries
        });
        assertFees({
            expectedTotalfeesInPool: expectedFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testWithdrawalFeesDuringDetach(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        borrowingFees = borrowAmount.mul(borrowingFeesRate);

        vm.prank(borrower, borrower);
        emit Borrowed(borrowAmount, borrowingFees, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(1);

        assertFees({
            expectedTotalfeesInPool: borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        uint256 withdrawalFees = (depositAmount - borrowAmount).mul(withdrawalFeesRate);
        vm.recordLogs();
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.detach(positionId);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertDetachEventApprox({
            eventIndex: 4,
            expectedPositionId: positionId,
            expectedReceivedAmount: depositAmount - borrowAmount - withdrawalFees,
            expectedWithdrawalFees: withdrawalFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: withdrawalFees + borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFeesBeforeInflectionThresholdParitalExit(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, 10, loanDuration / 2 - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);

        borrowingFees = depositAmount.mulUp(borrowingFeesRate);

        uint256 expectedBorrowedAmount = (depositAmount /
            2 +
            accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        uint256 accrualsInterests = accrualsForDown(
            accrualsForDown(depositAmount / 2, timeDelta, _10p),
            loanDuration - timeDelta,
            _5p
        );

        uint256 realizedAccruals = accrualsForDown(depositAmount / 2, timeDelta, _10p);

        uint256 feeRate = exitFeesMinRate +
            (exitFeesInflectionRate - exitFeesMinRate).mul((ONE * timeDelta) / loanDuration).div(
                exitFeesInflectionThreshold
            );

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.exit(positionIdOne, depositAmount / 2);

        uint256 exitFees = (expectedBorrowedAmount + realizedAccruals - accrualsInterests).mulUp(feeRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: 0,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFeesBeforeInflectionThresholdFullExit(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, 0, loanDuration / 2 - 1);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);

        borrowingFees = depositAmount.mulUp(borrowingFeesRate);

        uint256 expectedBorrowedAmount = (depositAmount +
            accrualsForDown(depositAmount, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        uint256 accrualsInterests = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            _5p
        );

        uint256 realizedAccruals = accrualsForDown(depositAmount, timeDelta, _10p);

        uint256 feeRate = exitFeesMinRate +
            (exitFeesInflectionRate - exitFeesMinRate).mul((ONE * timeDelta) / loanDuration).div(
                exitFeesInflectionThreshold
            );

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);

        uint256 exitFees = (expectedBorrowedAmount + realizedAccruals - accrualsInterests).mulUp(feeRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFeesAtOrAfterInflectionThresholdParitalExit(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, loanDuration / 2, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);

        borrowingFees = depositAmount.mulUp(borrowingFeesRate);

        uint256 expectedBorrowedAmount = (depositAmount /
            2 +
            accrualsForDown(depositAmount / 2, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        uint256 accrualsInterests = accrualsForDown(
            accrualsForDown(depositAmount / 2, timeDelta, _10p),
            loanDuration - timeDelta,
            _5p
        );

        uint256 realizedAccruals = accrualsForDown(depositAmount / 2, timeDelta, _10p);

        uint256 feeRate = exitFeesInflectionRate +
            (exitFeesMaxRate - exitFeesInflectionRate)
                .mul(((ONE * timeDelta) / loanDuration) - exitFeesInflectionThreshold)
                .div(ONE - exitFeesInflectionThreshold);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.exit(positionIdOne, depositAmount / 2);

        uint256 exitFees = (expectedBorrowedAmount + realizedAccruals - accrualsInterests).mulUp(feeRate);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertExitedEventApprox({
            eventIndex: 2,
            expectedPositionId: 0,
            expectedIsFullyExited: false,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount / 2,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertERC20Transfer({
            eventIndex: 3,
            from: custodian,
            to: rclAddress,
            expectedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests,
            entries: entries
        });
        assertERC20Transfer({
            eventIndex: 5,
            from: rclAddress,
            to: lenderOne,
            expectedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests - exitFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testExitFeesAtOrAfterInflectionThresholdFullExit(uint256 depositAmount, uint256 timeDelta) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 4);
        timeDelta = bound(timeDelta, loanDuration / 2, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 positionIdOne = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.prank(lenderTwo, lenderTwo);
        revolvingCreditLineInstance.deposit(_5p, depositAmount * 2, lenderOne);

        borrowingFees = depositAmount.mulUp(borrowingFeesRate);

        uint256 expectedBorrowedAmount = (depositAmount +
            accrualsForDown(depositAmount, loanDuration - timeDelta, _10p)).divUp(
                RAY + accrualsForDown(RAY, loanDuration - timeDelta, _5p),
                RAY
            );

        uint256 accrualsInterests = accrualsForDown(
            accrualsForDown(depositAmount, timeDelta, _10p),
            loanDuration - timeDelta,
            _5p
        );

        uint256 realizedAccruals = accrualsForDown(depositAmount, timeDelta, _10p);
        uint256 feeRate = exitFeesInflectionRate +
            (exitFeesMaxRate - exitFeesInflectionRate)
                .mul(((ONE * timeDelta) / loanDuration) - exitFeesInflectionThreshold)
                .div(ONE - exitFeesInflectionThreshold);

        skip(timeDelta);
        vm.prank(lenderOne, lenderOne);
        vm.recordLogs();
        revolvingCreditLineInstance.exit(positionIdOne, type(uint256).max);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        uint256 exitFees = (expectedBorrowedAmount + realizedAccruals - accrualsInterests).mulUp(feeRate);

        assertExitedEventApprox({
            eventIndex: 3,
            expectedPositionId: 0,
            expectedIsFullyExited: true,
            expectedUnborrowedAmount: 0,
            expectedBorrowedAmountToExit: depositAmount,
            expectedReceivedAmount: expectedBorrowedAmount + realizedAccruals - accrualsInterests - exitFees,
            expectedExitFees: exitFees,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + exitFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowingFees(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        borrowingFees = borrowAmount.mul(borrowingFeesRate);

        vm.prank(borrower, borrower);
        emit Borrowed(borrowAmount, borrowingFees, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(1);

        assertFees({
            expectedTotalfeesInPool: borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayBaseEpochSingleTick(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        borrowingFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees;
        skip(loanDuration);
        vm.recordLogs();
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + expectedYieldNetFees.divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + expectedYieldNetFees,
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
            expectedCurrentValue: depositAmount + expectedYieldNetFees,
            expectedUnborrowedAmount: depositAmount + expectedYieldNetFees,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayNewEpochSingleTick(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount - minDepositAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);

        borrowingFees = borrowAmount.mul(borrowingFeesRate) + minDepositAmount.mul(borrowingFeesRate);
        interestFeesBaseEpoch = accrualsForUp(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate);
        uint256 interestFeesNewEpoch = accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees =
            accrualsForUp(minDepositAmount, loanDuration, _5p) +
            accrualsForUp(borrowAmount, loanDuration, _5p) -
            interestFeesNewEpoch -
            interestFeesBaseEpoch;

        vm.prank(borrower, borrower);
        vm.recordLogs();

        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount + minDepositAmount + expectedYieldNetFees,
            expectedInterestFees: interestFeesNewEpoch + interestFeesBaseEpoch,
            entries: entries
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
            expectedBorrowed: borrowAmount,
            expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(minDepositAmount, loanDuration, _5p)).divDown(minDepositAmount, RAY) -
                    (interestFeesBaseEpoch).divDown(minDepositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: minDepositAmount +
                        (depositAmount + accrualsForDown(borrowAmount, loanDuration, _5p) - interestFeesNewEpoch).div(
                            RAY +
                                (accrualsForDown(minDepositAmount, loanDuration, _5p) - interestFeesBaseEpoch).divDown(
                                    minDepositAmount,
                                    RAY
                                ),
                            RAY
                        ),
                    borrowed: 0,
                    available: minDepositAmount + depositAmount + expectedYieldNetFees,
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
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: minDepositAmount +
                accrualsForDown(minDepositAmount, loanDuration, _5p) -
                interestFeesBaseEpoch,
            expectedUnborrowedAmount: minDepositAmount +
                accrualsForDown(minDepositAmount, loanDuration, _5p) -
                interestFeesBaseEpoch,
            expectedBorrowedAmount: 0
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
            positionId: 1,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                interestFeesNewEpoch,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) -
                interestFeesNewEpoch,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: interestFeesNewEpoch + interestFeesBaseEpoch + borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testNewEpochSingleTickLateRepay(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDeltaIntoLateRepay
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);
        timeDeltaIntoLateRepay = bound(timeDeltaIntoLateRepay, 1, 365 days);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration + timeDeltaIntoLateRepay);

        borrowingFees = borrowAmount.mul(borrowingFeesRate) + depositAmount.mul(borrowingFeesRate);
        interestFeesBaseEpoch = (accrualsForUp(depositAmount, loanDuration, _5p) +
            accrualsForDown(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mulUp(interestFeesRate);
        uint256 interestFeesNewEpoch = (accrualsForUp(borrowAmount, loanDuration, _5p) +
            accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate)).mulUp(interestFeesRate);
        expectedYieldNetFees =
            accrualsForUp(depositAmount, loanDuration, _5p) +
            accrualsForUp(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
            accrualsForUp(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) +
            accrualsForUp(borrowAmount, loanDuration, _5p) -
            interestFeesNewEpoch -
            interestFeesBaseEpoch;

        vm.prank(borrower, borrower);
        vm.recordLogs();

        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 3,
            expectedRepaidAmount: borrowAmount + depositAmount + expectedYieldNetFees,
            expectedInterestFees: interestFeesNewEpoch + interestFeesBaseEpoch,
            entries: entries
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
            expectedBorrowed: borrowAmount,
            expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });
        uint256 endOfLoanValue = depositAmount +
            accrualsForDown(borrowAmount, loanDuration, _5p) +
            accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
            interestFeesNewEpoch;
        uint256 yf = RAY +
            accrualsForDown(depositAmount, loanDuration, _5p).divDown(depositAmount, RAY) +
            accrualsForDown(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate).divDown(depositAmount, RAY) -
            (interestFeesBaseEpoch).divDown(depositAmount, RAY);
        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: yf,
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 2,
                    adjustedDeposits: depositAmount + (endOfLoanValue).div(yf, RAY),
                    borrowed: 0,
                    available: depositAmount + depositAmount + expectedYieldNetFees,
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
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFeesBaseEpoch,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(depositAmount, loanDuration, _5p) +
                accrualsForDown(depositAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFeesBaseEpoch,
            expectedBorrowedAmount: 0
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
            positionId: 1,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 1,
            expectedCurrentValue: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFeesNewEpoch,
            expectedUnborrowedAmount: depositAmount +
                accrualsForDown(borrowAmount, loanDuration, _5p) +
                accrualsForDown(borrowAmount, timeDeltaIntoLateRepay, lateRepaymentFeeRate) -
                interestFeesNewEpoch,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: interestFeesNewEpoch + interestFeesBaseEpoch + borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testRepayFeesMultipleTicksNewEpochs(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 timeDelta
    ) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, (maxBorrowableAmount - 2 * minDepositAmount) / 2);
        borrowAmount = bound(borrowAmount, depositAmount + minDepositAmount, 2 * depositAmount);
        timeDelta = bound(timeDelta, 0, loanDuration);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, minDepositAmount, lenderOne);

        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * minDepositAmount);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        skip(timeDelta);
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration - timeDelta);

        borrowingFees = borrowAmount.mul(borrowingFeesRate) + (2 * minDepositAmount).mul(borrowingFeesRate);
        interestFeesBaseEpoch = (accrualsForUp(minDepositAmount, loanDuration, _5p) +
            accrualsForUp(minDepositAmount, loanDuration, _10p)).mulUp(interestFeesRate);
        uint256 interestFeesNewEpoch = (accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
            accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p)).mulUp(interestFeesRate);

        expectedYieldNetFees =
            accrualsForUp(minDepositAmount, loanDuration, _5p) +
            accrualsForUp(minDepositAmount, loanDuration, _10p) +
            accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) +
            accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p) -
            interestFeesNewEpoch -
            interestFeesBaseEpoch;

        vm.prank(borrower, borrower);
        vm.recordLogs();

        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 6,
            expectedRepaidAmount: borrowAmount + 2 * minDepositAmount + expectedYieldNetFees,
            expectedInterestFees: interestFeesNewEpoch + interestFeesBaseEpoch,
            entries: entries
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
            positionId: 0,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 0,
            expectedCurrentValue: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                accrualsForUp(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _5p) -
                accrualsForUp(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: minDepositAmount,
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
            expectedCurrentValue: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) -
                accrualsForUp(minDepositAmount, loanDuration, _10p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: minDepositAmount +
                accrualsForUp(minDepositAmount, loanDuration, _10p) -
                accrualsForUp(minDepositAmount, loanDuration, _10p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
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
            positionId: 2,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 2,
            expectedCurrentValue: depositAmount +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p) -
                accrualsForUp(depositAmount, loanDuration - timeDelta, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 1,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 3,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: 3,
            expectedCurrentValue: depositAmount +
                accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p) -
                accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p) -
                accrualsForUp(borrowAmount - depositAmount, loanDuration - timeDelta, _10p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    (accrualsForDown(minDepositAmount, loanDuration, _5p)).divDown(minDepositAmount, RAY) -
                    (accrualsForDown(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate)).divDown(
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
                        (depositAmount +
                            accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                            accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mulUp(interestFeesRate)).div(
                                RAY +
                                    (accrualsForDown(minDepositAmount, loanDuration, _5p)).divDown(
                                        minDepositAmount,
                                        RAY
                                    ) -
                                    (accrualsForDown(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate))
                                        .divDown(minDepositAmount, RAY),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _5p) -
                        accrualsForDown(minDepositAmount, loanDuration, _5p).mulUp(interestFeesRate) +
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p) -
                        accrualsForDown(depositAmount, loanDuration - timeDelta, _5p).mulUp(interestFeesRate),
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
                    (accrualsForDown(minDepositAmount, loanDuration, _10p)).divDown(minDepositAmount, RAY) -
                    (accrualsForDown(minDepositAmount, loanDuration, _10p).mulUp(interestFeesRate)).divDown(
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
                        (depositAmount +
                            accrualsForDown(borrowAmount - depositAmount, loanDuration - timeDelta, _10p) -
                            accrualsForDown(borrowAmount - depositAmount, loanDuration - timeDelta, _10p).mulUp(
                                interestFeesRate
                            )).div(
                                RAY +
                                    (accrualsForDown(minDepositAmount, loanDuration, _10p)).divDown(
                                        minDepositAmount,
                                        RAY
                                    ) -
                                    (accrualsForDown(minDepositAmount, loanDuration, _10p).mulUp(interestFeesRate))
                                        .divDown(minDepositAmount, RAY),
                                RAY
                            ),
                    borrowed: 0,
                    available: minDepositAmount +
                        depositAmount +
                        accrualsForDown(minDepositAmount, loanDuration, _10p) -
                        accrualsForDown(minDepositAmount, loanDuration, _10p).mulUp(interestFeesRate) +
                        accrualsForDown(borrowAmount - depositAmount, loanDuration - timeDelta, _10p) -
                        accrualsForDown(borrowAmount - depositAmount, loanDuration - timeDelta, _10p).mulUp(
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

        assertFees({
            expectedTotalfeesInPool: interestFeesNewEpoch + interestFeesBaseEpoch + borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testTwoBorrowCycleWithDetachedPositions(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, 2 * minDepositAmount, maxBorrowableAmount);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount - minDepositAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne);
        uint256 positionId = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);

        vm.prank(borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        borrowingFees = uint256(borrowAmount).mul(borrowingFeesRate);
        assertApproxEqAbs(
            feesController.getTotalFeesAvailableForTokenGovernance(address(token)),
            0,
            5,
            'total fees error'
        );
        assertApproxEqAbs(
            feesController.getTotalFeesInPool(address(revolvingCreditLineInstance)),
            borrowingFees,
            5,
            'due fees error'
        );

        vm.prank(lenderOne);
        revolvingCreditLineInstance.detach(positionId);

        uint256 withdrawalFee = uint256(depositAmount - borrowAmount).mul(withdrawalFeesRate);

        assertApproxEqAbs(
            feesController.getTotalFeesAvailableForTokenGovernance(address(token)),
            0,
            5,
            'total fees error'
        );
        assertApproxEqAbs(
            feesController.getTotalFeesInPool(address(revolvingCreditLineInstance)),
            borrowingFees + withdrawalFee,
            5,
            'due fees error'
        );

        skip(loanDuration);

        interestFeesBaseEpoch = accrualsForUp(borrowAmount, loanDuration, _10p).mulUp(interestFeesRate);

        expectedYieldNetFees = accrualsForUp(borrowAmount, loanDuration, _10p) - interestFeesBaseEpoch;

        vm.prank(borrower, borrower);
        vm.recordLogs();

        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFeesBaseEpoch,
            entries: entries
        });

        assertFees({
            expectedTotalfeesInPool: borrowingFees + withdrawalFee + interestFeesBaseEpoch,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _10p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _10p) -
                interestFeesBaseEpoch,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _10p) -
                interestFeesBaseEpoch,
            expectedBorrowedAmount: 0
        });

        vm.prank(borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);

        assertFees({
            expectedTotalfeesInPool: interestFeesBaseEpoch + borrowingFees * 2 + withdrawalFee,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 0,
                creationTimestamp: 1,
                optOutLoanId: 0,
                detachLoanId: 1,
                detached: DataTypes.PositionDetachedAmounts({
                    borrowed: borrowAmount,
                    expectedAccruals: accrualsForDown(borrowAmount, loanDuration, _10p)
                }),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: positionId,
            expectedOwner: lenderOne
        });
        assertPositionGetters({
            positionId: positionId,
            expectedCurrentValue: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _10p) -
                interestFeesBaseEpoch,
            expectedUnborrowedAmount: borrowAmount +
                accrualsForDown(borrowAmount, loanDuration, _10p) -
                interestFeesBaseEpoch -
                borrowAmount,
            expectedBorrowedAmount: borrowAmount
        });
    }

    function testBorrowAndRepayFeesWithRolloverNoFundsPaidOrReceivedByBorrower(
        uint256 depositAmount,
        uint256 borrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);

        uint256 newBorrowToCoverRepay = (accrualsForUp(borrowAmount, loanDuration, _5p) + borrowAmount).divUp(
            ONE - borrowingFeesRate
        );
        interestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees;

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        uint256 borrowingFeesFirstLoan = borrowAmount.mulUp(borrowingFeesRate);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - borrowingFeesFirstLoan, borrowingFeesFirstLoan, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);

        uint256 borrowingFeesSecondLoan = newBorrowToCoverRepay.mulUp(borrowingFeesRate);
        vm.prank(borrower, borrower);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(newBorrowToCoverRepay - borrowingFeesSecondLoan, borrowingFeesSecondLoan, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.rollover(borrower, 0);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertERC20Transfer({
            eventIndex: 6,
            from: custodian,
            to: rclAddress,
            expectedAmount: borrowingFeesSecondLoan + interestFees,
            entries: entries
        });

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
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
            expectedCurrentValue: depositAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                interestFees -
                newBorrowToCoverRepay,
            expectedBorrowedAmount: newBorrowToCoverRepay
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
                    interestFees.divDown(depositAmount, RAY) +
                    accrualsForDown(newBorrowToCoverRepay, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: newBorrowToCoverRepay,
                    available: depositAmount +
                        accrualsForUp(borrowAmount, loanDuration, _5p) -
                        interestFees -
                        newBorrowToCoverRepay,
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

        assertFees({
            expectedTotalfeesInPool: borrowingFeesSecondLoan + borrowingFeesFirstLoan + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowAndRepayFeesWithRolloverVoluntaryRepay(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);

        ///@dev we add ont due to seuqnces of arithmetic operations leading to different precisions
        uint256 newBorrowToCoverRepay = (accrualsForUp(borrowAmount, loanDuration, _5p) + borrowAmount).divDown(
            ONE - borrowingFeesRate
        ) + 1;
        interestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees;
        newBorrowAmount = bound(newBorrowAmount, minDepositAmount, newBorrowToCoverRepay - 1);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        uint256 borrowingFeesFirstLoan = borrowAmount.mulUp(borrowingFeesRate);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - borrowingFeesFirstLoan, borrowingFeesFirstLoan, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);

        uint256 borrowingFeesSecondLoan = newBorrowAmount.mulUp(borrowingFeesRate);
        vm.prank(borrower, borrower);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(newBorrowAmount - borrowingFeesSecondLoan, borrowingFeesSecondLoan, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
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
            expectedCurrentValue: depositAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                interestFees -
                newBorrowAmount,
            expectedBorrowedAmount: newBorrowAmount
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
                    interestFees.divDown(depositAmount, RAY) +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: newBorrowAmount,
                    available: depositAmount +
                        accrualsForUp(borrowAmount, loanDuration, _5p) -
                        interestFees -
                        newBorrowAmount,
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

        assertFees({
            expectedTotalfeesInPool: borrowingFeesSecondLoan + borrowingFeesFirstLoan + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testBorrowAndRepayFeesWithRolloverIncreasedBorrow(
        uint256 depositAmount,
        uint256 borrowAmount,
        uint256 newBorrowAmount
    ) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount / 2);
        borrowAmount = bound(borrowAmount, minDepositAmount, depositAmount / 2);

        ///@dev we add ont due to seuqnces of arithmetic operations leading to different precisions
        uint256 newBorrowToCoverRepay = (accrualsForUp(borrowAmount, loanDuration, _5p) + borrowAmount).divDown(
            ONE - borrowingFeesRate
        ) + 1;
        interestFees = accrualsForUp(borrowAmount, loanDuration, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees;
        newBorrowAmount = bound(newBorrowAmount, newBorrowToCoverRepay + 1, newBorrowToCoverRepay + depositAmount / 4);

        vm.startPrank(governance, governance);
        revolvingCreditLineInstance.toggleRolloverEnabled();
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        vm.prank(borrower, borrower);
        uint256 borrowingFeesFirstLoan = borrowAmount.mulUp(borrowingFeesRate);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(borrowAmount - borrowingFeesFirstLoan, borrowingFeesFirstLoan, borrower);
        revolvingCreditLineInstance.borrow(borrower, borrowAmount);
        skip(loanDuration);

        uint256 borrowingFeesSecondLoan = newBorrowAmount.mulUp(borrowingFeesRate);
        vm.prank(borrower, borrower);
        vm.expectEmit(false, false, false, true);
        emit Borrowed(newBorrowAmount - borrowingFeesSecondLoan, borrowingFeesSecondLoan, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.rollover(borrower, newBorrowAmount);
        Vm.Log[] memory entries = vm.getRecordedLogs();

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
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
            expectedCurrentValue: depositAmount + accrualsForUp(borrowAmount, loanDuration, _5p) - interestFees,
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, loanDuration, _5p) -
                interestFees -
                newBorrowAmount,
            expectedBorrowedAmount: newBorrowAmount
        });

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY +
                    accrualsForDown(borrowAmount, loanDuration, _5p).divDown(depositAmount, RAY) -
                    interestFees.divDown(depositAmount, RAY) +
                    accrualsForDown(newBorrowAmount, loanDuration, _5p).divDown(depositAmount, RAY),
                loanStartEpochId: 1,
                currentEpochId: 2,
                latestLoanId: 2,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: newBorrowAmount,
                    available: depositAmount +
                        accrualsForUp(borrowAmount, loanDuration, _5p) -
                        interestFees -
                        newBorrowAmount,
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

        assertFees({
            expectedTotalfeesInPool: borrowingFeesSecondLoan + borrowingFeesFirstLoan + interestFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    // Early repays tests with fees

    function testEarlyRepayBaseEpochSingleTick(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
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

        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        Vm.Log[] memory entries = vm.getRecordedLogs();

        borrowingFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, timeDelta, _5p) - interestFees;

        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        assertTickStateMultiCycle({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + expectedYieldNetFees.divDown(depositAmount, RAY),
                loanStartEpochId: 0,
                currentEpochId: 1,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    positionsCount: 1,
                    adjustedDeposits: depositAmount,
                    borrowed: 0,
                    available: depositAmount + expectedYieldNetFees,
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
            expectedCurrentValue: depositAmount + expectedYieldNetFees,
            expectedUnborrowedAmount: depositAmount + expectedYieldNetFees,
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: interestFees + borrowingFees,
            expectedTotalFeesAvailable: 0,
            feesController: feesController
        });
    }

    function testEarlyRepayWithNewEpochs(uint256 depositAmount, uint256 borrowAmount, uint256 timeDelta) public {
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
        vm.prank(borrower, borrower);
        vm.recordLogs();
        revolvingCreditLineInstance.repay();
        {
            Vm.Log[] memory entries = vm.getRecordedLogs();

            borrowingFees = borrowAmount.mulUp(borrowingFeesRate) + depositAmount.mulUp(borrowingFeesRate);
            interestFees =
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulUp(interestFeesRate) +
                accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulUp(interestFeesRate);
            expectedYieldNetFees =
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) +
                accrualsForUp(borrowAmount, timeDelta / 2, _5p) -
                interestFees;

            assertTickRepaidEventApprox({
                eventIndex: 2,
                expectedRate: _5p,
                expectedAvailableAmount: 2 * depositAmount + expectedYieldNetFees,
                entries: entries
            });
            assertRepaidEventApprox({
                eventIndex: 3,
                expectedRepaidAmount: depositAmount + borrowAmount + expectedYieldNetFees,
                expectedInterestFees: interestFees,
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

        yieldFactor =
            RAY +
            (accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                accrualsForDown(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulDown(interestFeesRate)).divUp(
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
                    positionsCount: 2,
                    adjustedDeposits: depositAmount +
                        (depositAmount +
                            accrualsForDown(borrowAmount, timeDelta / 2, _5p) -
                            accrualsForDown(borrowAmount, timeDelta / 2, _5p).mulUp(interestFeesRate)).divDown(
                                yieldFactor,
                                RAY
                            ),
                    borrowed: 0,
                    available: 2 * depositAmount + expectedYieldNetFees,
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
            positionId: positionIdBaseEpoch,
            expectedCurrentValue: depositAmount +
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p) -
                accrualsForUp(depositAmount, timeDelta / 2 + timeDelta / 2, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });
        assertPositionGetters({
            positionId: positionIdNewEpoch,
            expectedCurrentValue: depositAmount +
                accrualsForUp(borrowAmount, timeDelta / 2, _5p) -
                accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulUp(interestFeesRate),
            expectedUnborrowedAmount: depositAmount +
                accrualsForUp(borrowAmount, timeDelta / 2, _5p) -
                accrualsForUp(borrowAmount, timeDelta / 2, _5p).mulUp(interestFeesRate),
            expectedBorrowedAmount: 0
        });

        assertFees({
            expectedTotalfeesInPool: interestFees + borrowingFees,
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

        borrowingFees = borrowAmount.mulUp(borrowingFeesRate);
        interestFees = accrualsForUp(borrowAmount, timeDelta, _5p).mulUp(interestFeesRate);
        expectedYieldNetFees = accrualsForUp(borrowAmount, timeDelta, _5p) - interestFees;

        assertTickRepaidEventApprox({
            eventIndex: 1,
            expectedRate: _5p,
            expectedAvailableAmount: borrowAmount + expectedYieldNetFees,
            entries: entries
        });
        assertRepaidEventApprox({
            eventIndex: 2,
            expectedRepaidAmount: borrowAmount + expectedYieldNetFees,
            expectedInterestFees: interestFees,
            entries: entries
        });

        assertRCLState({expectedPhase: DataTypes.PoolPhase.OPEN, expectedTotalBorrowed: 0, expectedTotalToBeRepaid: 0});

        yieldFactor = RAY + accrualsForDown(borrowAmount, loanDuration, _5p).div(depositAmount, RAY);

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
                    adjustedDeposits: (borrowAmount + expectedYieldNetFees).divUp(yieldFactor, RAY),
                    borrowed: 0,
                    available: borrowAmount + expectedYieldNetFees,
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
            expectedCurrentValue: borrowAmount + expectedYieldNetFees,
            expectedUnborrowedAmount: borrowAmount + expectedYieldNetFees,
            expectedBorrowedAmount: 0
        });
    }
}
