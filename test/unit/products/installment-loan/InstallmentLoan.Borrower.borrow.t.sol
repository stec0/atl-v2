// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/common/fees/CentralFeesController.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';

contract InstallmentLoanBorrowersBorrowTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanBorrowersBorrowTest contract');
        instanceAddress = address(installmentLoanA);
    }

    function testBorrowOutsideOriginationPhase() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanA.borrow(ONE, borrower);
    }

    function testBorrowUnauthorizedBorrower() public {
        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_ONLY_BORROWER.selector);
        installmentLoanA.borrow(ONE, borrower);
    }

    function testBorrowOriginationPhaseExpired() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        vm.expectRevert(LoanErrors.LOAN_ORIGINATION_PHASE_EXPIRED.selector);
        installmentLoanA.borrow(ONE, borrower);
    }

    function testBorrowFromEmptyPool() public {
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_NO_LIQUIDITY.selector);
        installmentLoanA.borrow(ONE, borrower);
    }

    function testBorrowWithBorrowLessThenMinOriginationAmount(uint256 depositAmount, uint256 borrowAmount) public {
        depositAmount = bound(depositAmount, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(borrowAmount, 1, minOriginationAmount - 1);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        installmentLoanA.borrow(borrowAmount, borrower);
    }

    function testBorrowOneTick(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        vm.prank(borrower, borrower);
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, installmentPayment, earnings);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        installmentLoanA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositAmount,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositAmount,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowAfterBorrowFails() public {
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, 15 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
            10 ether,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, 10 ether, 0, installmentPayment, earnings);
        vm.prank(borrower, borrower);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, 10 ether, 0, 0);
        installmentLoanA.borrow(10 ether, borrower);

        // Second Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_INVALID_PHASE.selector);
        installmentLoanA.borrow(1 ether, borrower);
    }

    function testBorrowThreeTicks(
        uint256 depositOne,
        uint256 depositTwo,
        uint256 depositThree,
        uint256 borrowAmount
    ) public {
        depositOne = bound(depositOne, minOriginationAmount, minOriginationAmount + ONE);
        depositTwo = bound(depositTwo, minOriginationAmount, minOriginationAmount + ONE);
        depositThree = bound(depositThree, minOriginationAmount, HUNDRED_BILLION);
        {
            uint256 borrowCeiling = (depositOne + depositTwo + depositThree) > targetOriginationAmount
                ? targetOriginationAmount
                : depositOne + depositTwo + depositThree;
            borrowAmount = bound(borrowAmount, depositOne + depositTwo + 1, borrowCeiling);
        }
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        vm.prank(lenderTwo, lenderTwo);
        uint256 positionTwo = installmentLoanA.deposit(_6p, depositTwo, lenderOne);

        vm.prank(lenderThree, lenderThree);
        uint256 positionThree = installmentLoanA.deposit(_7p, depositThree, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        {
            vm.prank(borrower, borrower);
            {
                (uint256 installmentPaymentTickOne, uint256 earningsTickOne) = installmentPaymentFor(
                    depositOne,
                    paymentPeriod,
                    _5p,
                    poolAConfigs.loanDuration / paymentPeriod,
                    ONE
                );
                vm.expectEmit(true, true, true, true);
                emit TickBorrowed(
                    _5p,
                    depositOne,
                    borrowAmount - depositOne,
                    installmentPaymentTickOne,
                    earningsTickOne
                );
            }
            {
                (uint256 installmentPaymentTickTwo, uint256 earningsTickTwo) = installmentPaymentFor(
                    depositTwo,
                    paymentPeriod,
                    _6p,
                    poolAConfigs.loanDuration / paymentPeriod,
                    ONE
                );
                vm.expectEmit(true, true, true, true);
                emit TickBorrowed(
                    _6p,
                    depositTwo,
                    borrowAmount - depositOne - depositTwo,
                    installmentPaymentTickTwo,
                    earningsTickTwo
                );
            }
            {
                (uint256 installmentPaymentTickThree, uint256 earningsTickThree) = installmentPaymentFor(
                    borrowAmount - depositOne - depositTwo,
                    paymentPeriod,
                    _7p,
                    poolAConfigs.loanDuration / paymentPeriod,
                    ONE
                );
                vm.expectEmit(true, true, true, true);
                emit TickBorrowed(
                    _7p,
                    borrowAmount - depositOne - depositTwo,
                    0,
                    installmentPaymentTickThree,
                    earningsTickThree
                );
            }
            vm.expectEmit(true, false, false, true);
            emit Borrowed(borrower, borrowAmount, 0, 0);
            installmentLoanA.borrow(borrowAmount, borrower);
        }

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne + depositTwo + depositThree,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        {
            (uint256 installmentPaymentTickOne, uint256 earningsTickOne) = installmentPaymentFor(
                depositOne,
                paymentPeriod,
                _5p,
                poolAConfigs.loanDuration / paymentPeriod,
                ONE
            );

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositOne,
                expectedBorrowedAmount: depositOne,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: installmentPaymentTickOne,
                expectedSinglePaymentEarnings: earningsTickOne
            });
        }
        {
            (uint256 installmentPaymentTickTwo, uint256 earningsTickTwo) = installmentPaymentFor(
                depositTwo,
                paymentPeriod,
                _6p,
                poolAConfigs.loanDuration / paymentPeriod,
                ONE
            );

            assertTickState({
                rate: _6p,
                expectedDepositedAmount: depositTwo,
                expectedBorrowedAmount: depositTwo,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: installmentPaymentTickTwo,
                expectedSinglePaymentEarnings: earningsTickTwo
            });
        }
        {
            (uint256 installmentPaymentTickThree, uint256 earningsTickThree) = installmentPaymentFor(
                borrowAmount - depositOne - depositTwo,
                paymentPeriod,
                _7p,
                poolAConfigs.loanDuration / paymentPeriod,
                ONE
            );

            assertTickState({
                rate: _7p,
                expectedDepositedAmount: depositThree,
                expectedBorrowedAmount: borrowAmount - depositOne - depositTwo,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: installmentPaymentTickThree,
                expectedSinglePaymentEarnings: earningsTickThree
            });
        }

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: depositOne,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        positionId = positionTwo;
        assertPositionState({
            expectedDepositedAmount: depositTwo,
            expectedRate: _6p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositTwo,
            expectedRepartitionBorrowedAmount: depositTwo,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
        positionId = positionThree;
        assertPositionState({
            expectedDepositedAmount: depositThree,
            expectedRate: _7p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositThree,
            expectedRepartitionBorrowedAmount: borrowAmount - depositOne - depositTwo,
            expectedRepartitionWithdrawable: depositThree - (borrowAmount - depositOne - depositTwo),
            positionExists: true
        });
    }

    function testBorrowWithCancellationFee(uint256 depositAmount, uint256 borrowAmount) public {
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerB.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdB)), borrower);
        // Escrow cancellation fee
        vm.prank(borrower, borrower);
        installmentLoanB.enableBookBuildingPhase();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanB.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolBConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanB.enableOriginationPhase();

        // Borrow
        uint256 cancellationFee = uint256(poolBConfigs.cancellationFeePc).mul(uint256(10 ether));

        (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolBConfigs.loanDuration / paymentPeriod,
            ONE
        );

        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, installmentPayment, earnings);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, cancellationFee);
        vm.prank(borrower, borrower);
        installmentLoanB.borrow(borrowAmount, borrower);
        instanceAddress = address(installmentLoanB);
        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowWithBorrowingFee(uint256 depositAmount, uint256 borrowAmount, uint256 borrowingFeeRate) public {
        borrowingFeeRate = bound(borrowingFeeRate, ONE / 1000, ONE - 1);
        borrowAmount = bound(borrowAmount, minOriginationAmount, targetOriginationAmount);
        depositAmount = bound(depositAmount, borrowAmount, HUNDRED_BILLION);

        vm.prank(governance, governance);
        feesController.setBorrowingFeesRate(address(installmentLoanA), borrowingFeeRate);
        vm.startPrank(governance, governance);

        // Permissions
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);
        vm.stopPrank();

        // Deposit
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositAmount, lenderOne);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        {
            (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
                borrowAmount,
                paymentPeriod,
                _5p,
                poolAConfigs.loanDuration / paymentPeriod,
                ONE
            );

            vm.expectEmit(true, true, true, true);
            emit TickBorrowed(_5p, borrowAmount, 0, installmentPayment, earnings);
        }
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, borrowAmount.mulUp(borrowingFeeRate), 0);
        vm.prank(borrower, borrower);
        installmentLoanA.borrow(borrowAmount, borrower);
        {
            (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
                borrowAmount,
                paymentPeriod,
                _5p,
                poolAConfigs.loanDuration / paymentPeriod,
                ONE
            );

            assertGlobals({
                expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
                expectedDeposits: depositAmount,
                expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
                expectedTotalBorrowed: borrowAmount,
                expectedAccruals: 0
            });

            assertTickState({
                rate: _5p,
                expectedDepositedAmount: depositAmount,
                expectedBorrowedAmount: borrowAmount,
                expectedRepaidAmount: 0,
                expectedSinglePaymentAmount: installmentPayment,
                expectedSinglePaymentEarnings: earnings
            });
        }
        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositAmount,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositAmount,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositAmount - borrowAmount,
            positionExists: true
        });
    }

    function testBorrowBelowMinOriginationAmount(uint256 depositOne, uint256 borrowAmount) public {
        depositOne = bound(depositOne, minDepositAmount, minOriginationAmount - 1);
        borrowAmount = bound(borrowAmount, depositOne, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
            depositOne,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );
        vm.prank(borrower, borrower);

        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, depositOne, 0, installmentPayment, earnings);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, depositOne, 0, 0);
        installmentLoanA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: depositOne,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: depositOne,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount > depositOne ? depositOne : borrowAmount,
            expectedRepartitionWithdrawable: 0,
            positionExists: true
        });
    }

    function testBorrowMoreThanTargetOriginationAmountRevert() public {
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, 5 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_OUT_OF_RANGE.selector);
        installmentLoanA.borrow(targetOriginationAmount + ONE, borrower);
    }

    function testBorrowMoreThanDepositsRevert() public {
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, 5 ether, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        vm.prank(borrower, borrower);
        vm.expectRevert(LoanErrors.LOAN_BORROW_AMOUNT_TOO_HIGH.selector);
        installmentLoanA.borrow(6 ether, borrower);
    }

    function testBorrowBetweenMinAndTargetOriginationAmountsLessThanDeposits(
        uint256 depositOne,
        uint256 borrowAmount
    ) public {
        depositOne = bound(depositOne, minOriginationAmount, HUNDRED_BILLION);
        borrowAmount = bound(
            borrowAmount,
            minOriginationAmount,
            targetOriginationAmount > depositOne ? depositOne : targetOriginationAmount
        );

        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);
        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        // Borrow
        (uint256 installmentPayment, uint256 earnings) = installmentPaymentFor(
            borrowAmount,
            paymentPeriod,
            _5p,
            poolAConfigs.loanDuration / paymentPeriod,
            ONE
        );

        vm.prank(borrower, borrower);

        vm.expectEmit(true, true, true, true);
        emit TickBorrowed(_5p, borrowAmount, 0, installmentPayment, earnings);
        vm.expectEmit(true, false, false, true);
        emit Borrowed(borrower, borrowAmount, 0, 0);
        installmentLoanA.borrow(borrowAmount, borrower);

        assertGlobals({
            expectedPoolPhase: LoanTypes.PoolPhase.ISSUED,
            expectedDeposits: depositOne,
            expectedTotalPaymentsCount: poolAConfigs.loanDuration / paymentPeriod,
            expectedTotalBorrowed: borrowAmount,
            expectedAccruals: 0
        });

        assertTickState({
            rate: _5p,
            expectedDepositedAmount: depositOne,
            expectedBorrowedAmount: borrowAmount,
            expectedRepaidAmount: 0,
            expectedSinglePaymentAmount: installmentPayment,
            expectedSinglePaymentEarnings: earnings
        });

        positionId = positionOne;
        assertPositionState({
            expectedDepositedAmount: depositOne,
            expectedRate: _5p,
            expectedDepositBlockNumber: 1,
            expectedHasPartiallyWithdrawn: false,
            expectedNumberOfPaymentsWithdrawn: 0,
            expectedCurrentValue: depositOne,
            expectedRepartitionBorrowedAmount: borrowAmount,
            expectedRepartitionWithdrawable: depositOne - borrowAmount,
            positionExists: true
        });
    }
}
