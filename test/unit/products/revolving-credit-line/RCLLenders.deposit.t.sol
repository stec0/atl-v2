// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract RCLLenderDepositTest is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'RCLLenderDepositTest contract');
    }

    function testDepositPoolPhaseNotOpenRevert() public {
        setPhase(DataTypes.PoolPhase.CLOSED);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
    }

    function testZeroDepositNotAllowedRevert(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, 0, minDepositAmount - 1);
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_DEPOSIT_AMOUNT_TOO_LOW.selector);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
    }

    function testDepositUnauthorizedLenderRevert() public {
        vm.prank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
    }

    function testDepositUnauthorizedReceivingLenderRevertOne() public {
        address lenderAllower = address(uint160(uint256(keccak256('LENDER_ALLOWER'))));

        vm.startPrank(governance);
        rolesManager.toggleRestrictionsForPool(uniquePoolIdentifier);
        rolesManager.grantRole(LENDER_ALLOWER_ROLE, lenderAllower);
        vm.stopPrank();

        vm.prank(lenderAllower);
        rolesManager.grantRole(keccak256(abi.encodePacked(LENDER_ROLE, uniquePoolIdentifier)), lenderOne);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderTwo);
    }

    function testDepositUnauthorizedReceivingLenderRevertTwo() public {
        bytes32 NOT_ALLOWED_LENDER_ROLE = keccak256(
            abi.encodePacked(rolesManager.NOT_ALLOWED_LENDER_ROLE(), uniquePoolIdentifier)
        );
        vm.prank(governance);
        rolesManager.grantRole(NOT_ALLOWED_LENDER_ROLE, lenderTwo);

        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_ONLY_LENDER.selector);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderTwo);
    }

    function testDepositRateTooLowNotAllowedRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MIN_RATE.selector);
        revolvingCreditLineInstance.deposit(_1p, minDepositAmount, lenderOne);
    }

    function testDepositRateTooHighNotAllowedRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_OUT_OF_BOUND_MAX_RATE.selector);
        revolvingCreditLineInstance.deposit(_20p, minDepositAmount, lenderOne);
    }

    function testDepositInvalidRateNotAllowedRevert() public {
        vm.prank(lenderOne, lenderOne);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_RATE_SPACING.selector);
        revolvingCreditLineInstance.deposit(_5p + _1p / 2, minDepositAmount, lenderOne);
    }

    function testStartNonStandardProcedureDepositRevert() public {
        // Permissions & setup
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        // Borrow
        vm.prank(borrower, borrower);
        revolvingCreditLineInstance.borrow(borrower, minDepositAmount);

        // Non Standard Repayment
        vm.startPrank(governance, governance);

        revolvingCreditLineInstance.startNonStandardProcedure(governance, 10 days);
        skip(10 days);
        revolvingCreditLineInstance.executeTimelock();
        vm.stopPrank();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(RevolvingCreditLineErrors.RCL_INVALID_PHASE.selector);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);
    }

    function testGetTokenUriZeroPositionDescriptor() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(keccak256(bytes(revolvingCreditLineInstance.tokenURI(0))), keccak256(''));
    }

    function testGetTokenUriPositionDescriptorSet() public {
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, minDepositAmount, lenderOne);

        assertEq(keccak256(bytes(revolvingCreditLineInstance.tokenURI(0))), keccak256(''));
    }

    function testDepositNoRunningLoan(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit Deposited(0, lenderOne, depositAmount, _5p, 0);
        vm.recordLogs();
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertERC20Transfer({
            eventIndex: 1,
            from: lenderOne,
            to: custodian,
            expectedAmount: depositAmount,
            entries: entries
        });

        assertEpochState({
            expectedPositionsCount: 0,
            rate: _5p,
            epochId: 0,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 0,
            expectedPrecedingLoanId: 0,
            expectedDeposited: 0,
            expectedIsBaseEpoch: false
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
    }

    function testDepositFirstNewEpoch(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        vm.startPrank(borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.stopPrank();
        vm.expectEmit(true, true, true, false);
        emit Transfer(address(0), lenderOne, 1);
        vm.expectEmit(true, true, true, false);
        emit Deposited(1, lenderOne, depositAmount, _5p, 1);
        vm.prank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);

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
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 0,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount / 2,
            expectedIsBaseEpoch: false
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount, loanDuration, _5p).div(depositAmount, RAY),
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
                    toBeAdjusted: depositAmount / 2,
                    borrowed: 0,
                    available: depositAmount / 2,
                    optedOut: 0,
                    positionsCount: 1,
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
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: block.timestamp,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: 1,
            expectedOwner: lenderOne
        });
    }

    function testDepositMultipleNewEpoch(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, maxBorrowableAmount);

        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();

        vm.prank(lenderOne, lenderOne);
        uint256 firstPosition = revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);
        vm.prank(borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount / 2);
        vm.prank(lenderOne, lenderOne);
        uint256 secondPosition = revolvingCreditLineInstance.deposit(_5p, depositAmount / 2, lenderOne);
        vm.prank(borrower);
        revolvingCreditLineInstance.borrow(borrower, depositAmount / 2);

        vm.expectEmit(true, true, true, false);
        emit Transfer(address(0), lenderOne, 2);
        vm.expectEmit(true, true, true, false);
        emit Deposited(secondPosition + 1, lenderOne, depositAmount, _5p, 2);
        uint256 thirdPosition = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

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
            expectedBorrowed: depositAmount / 2,
            expectedAccruals: accrualsForDown(depositAmount / 2, loanDuration, _5p),
            expectedLoanId: 1,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount / 2,
            expectedIsBaseEpoch: false
        });
        assertEpochState({
            expectedPositionsCount: 1,
            rate: _5p,
            epochId: 2,
            expectedBorrowed: 0,
            expectedAccruals: 0,
            expectedLoanId: 0,
            expectedPrecedingLoanId: 0,
            expectedDeposited: depositAmount,
            expectedIsBaseEpoch: false
        });

        assertTickState({
            expectedTick: SimplifiedTick({
                yieldFactor: RAY + accrualsForDown(depositAmount / 2, loanDuration, _5p).div(depositAmount / 2, RAY),
                loanStartEpochId: 0,
                currentEpochId: 2,
                latestLoanId: 1,
                optedOutPositionsCount: 0,
                baseEpochsAmounts: DataTypes.BaseEpochsAmounts({
                    reconfiguredPositionsCount: 0,
                    adjustedDeposits: depositAmount / 2,
                    borrowed: depositAmount / 2,
                    available: 0,
                    adjustedOptedOut: 0,
                    positionsCount: 1
                }),
                newEpochsAmounts: DataTypes.NewEpochsAmounts({
                    toBeAdjusted: depositAmount /
                        2 +
                        accrualsForDown(depositAmount / 2, loanDuration, _5p) +
                        depositAmount,
                    borrowed: depositAmount / 2,
                    available: depositAmount,
                    optedOut: 0,
                    positionsCount: 2,
                    reconfigured: 0
                }),
                detachedAmounts: DataTypes.TickDetachedAmounts({toBeAdjusted: 0, borrowed: 0, positionsCount: 0}),
                optedOutDetachedAmounts: DataTypes.OptedOutDetachedAmounts({borrowed: 0, endOfLoanValue: 0})
            }),
            rate: _5p
        });

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 0,
                creationTimestamp: block.timestamp,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: firstPosition,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount / 2,
                rate: _5p,
                epochId: 1,
                creationTimestamp: block.timestamp,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: secondPosition,
            expectedOwner: lenderOne
        });
        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _5p,
                epochId: 2,
                creationTimestamp: block.timestamp,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: thirdPosition,
            expectedOwner: lenderOne
        });
    }

    function testUnborrowedNewEpochPosition(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, maxBorrowableAmount / 2);
        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);
        revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        vm.stopPrank();
        vm.startPrank(governance, governance);
        rolesManager.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, uniquePoolIdentifier)), borrower);
        rolesManager.grantRole(keccak256(abi.encodePacked(REPAYER_ROLE, uniquePoolIdentifier)), borrower);
        vm.stopPrank();
        vm.prank(borrower);
        revolvingCreditLineInstance.borrow(borrower, 2 * depositAmount);
        skip(loanDuration / 2);
        vm.prank(lenderOne, lenderOne);
        uint256 position = revolvingCreditLineInstance.deposit(_10p, depositAmount, lenderOne);
        skip(loanDuration / 2);
        vm.startPrank(borrower);
        revolvingCreditLineInstance.repay();
        revolvingCreditLineInstance.borrow(borrower, depositAmount);
        vm.stopPrank();

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount,
                rate: _10p,
                epochId: 1,
                creationTimestamp: loanDuration / 2 + 1,
                optOutLoanId: 0,
                detachLoanId: 0,
                detached: DataTypes.PositionDetachedAmounts({borrowed: 0, expectedAccruals: 0}),
                reconfigured: DataTypes.PositionReconfiguredData({depositLoanId: 0, reconfiguredAmount: 0})
            }),
            positionId: position,
            expectedOwner: lenderOne
        });
    }

    function testDepositOnBehalfOfSomeoneElse(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        vm.expectEmit(true, true, true, false);
        emit Transfer(address(0), lenderTwo, 0);
        vm.expectEmit(true, true, true, false);
        emit Deposited(0, lenderTwo, depositAmount, _5p, 0);
        uint256 positionId = revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderTwo);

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
            expectedOwner: lenderTwo
        });
    }
}
