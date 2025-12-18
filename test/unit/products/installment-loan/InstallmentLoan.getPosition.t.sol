// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';
import './utils/Setup.sol';
import '../../../../src/libraries/FixedPointMathLib.sol';
import '../../../../src/interfaces/IPool.sol';
import '../../../../src/common/non-standard-repayment/ManagedNonStandardRepaymentModule.sol';

contract InstallmentLoanGetPositionTest is InstallmentLoanDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        vm.label(address(this), 'InstallmentLoanGetPositionTest contract');
    }

    function testGetPositionBookBuildingPhase(uint256 depositOne) public {
        depositOne = bound(depositOne, minOriginationAmount, HUNDRED_BILLION);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);
        (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) = installmentLoanA.getPosition(
            positionOne
        );

        assertEq(lenderOne, owner);
        assertEq(rate, _5p);
        assertEq(depositedAmount, depositOne);
        assertEq(uint256(status), uint256(PositionStatus.AVAILABLE));
    }

    function testGetPositionIssuedPhaseTickBorrowed(uint256 depositOne) public {
        depositOne = bound(depositOne, minOriginationAmount, targetOriginationAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        installmentLoanA.borrow(depositOne, borrower);

        (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) = installmentLoanA.getPosition(
            positionOne
        );

        assertEq(lenderOne, owner);
        assertEq(rate, _5p);
        assertEq(depositedAmount, depositOne);
        assertEq(uint256(status), uint256(PositionStatus.BORROWED));
    }

    function testGetPositionIssuedPhaseTickNotBorrowed(uint256 depositOne) public {
        depositOne = bound(depositOne, minOriginationAmount, targetOriginationAmount);
        vm.prank(lenderOne, lenderOne);
        installmentLoanA.deposit(_5p, depositOne, lenderOne);
        vm.prank(lenderTwo, lenderTwo);
        uint256 positionOne = installmentLoanA.deposit(_6p, depositOne, lenderTwo);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        installmentLoanA.borrow(depositOne, borrower);

        (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) = installmentLoanA.getPosition(
            positionOne
        );

        assertEq(lenderTwo, owner);
        assertEq(rate, _6p);
        assertEq(depositedAmount, depositOne);
        assertEq(uint256(status), uint256(PositionStatus.UNAVAILABLE));
    }

    function testGetPositionNoneStandardRepayment(uint256 depositOne) public {
        depositOne = bound(depositOne, minOriginationAmount, targetOriginationAmount);
        vm.prank(lenderOne, lenderOne);
        uint256 positionOne = installmentLoanA.deposit(_5p, depositOne, lenderOne);

        // Permissions
        vm.prank(governance, governance);
        rolesManagerA.grantRole(keccak256(abi.encodePacked(BORROWER_ROLE, instanceIdA)), borrower);

        // Enable origination phase
        vm.prank(governance, governance);
        skip(poolAConfigs.bookBuildingPeriodDuration + 1);
        installmentLoanA.enableOriginationPhase();

        vm.prank(borrower, borrower);
        installmentLoanA.borrow(depositOne, borrower);

        ManagedNonStandardRepaymentModule nonStandardRepaymentModule = new ManagedNonStandardRepaymentModule(
            'Default',
            'DFT',
            address(installmentLoanA)
        );

        // Start non standard repayment procedure
        vm.startPrank(governance, governance);
        installmentLoanA.startNonStandardProcedure(
            address(nonStandardRepaymentModule),
            installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY()
        );
        skip(installmentLoanA.NON_STANDARD_MIN_TIMELOCK_DELAY());
        installmentLoanA.executeTimelock();

        (address owner, uint256 rate, uint256 depositedAmount, PositionStatus status) = installmentLoanA.getPosition(
            positionOne
        );

        assertEq(owner, lenderOne);
        assertEq(rate, _5p);
        assertEq(depositedAmount, depositOne);
        assertEq(uint256(status), uint256(PositionStatus.UNAVAILABLE));
    }
}
