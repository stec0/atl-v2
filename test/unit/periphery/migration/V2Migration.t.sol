// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import 'ds-test/test.sol';

import 'src/periphery/migration/interfaces/IMigration.sol';
import 'src/periphery/migration/V2Migration.sol';
import '../../products/revolving-credit-line/utils/Setup.sol';

contract V2MigrationTestContract is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        vm.label(address(this), 'V2MigrationTestContract contract');
    }

    function testWrongInputsRevert() public {
        V2Migration migration;

        vm.expectRevert(IMigration.MIG_ZERO_INPUT.selector);
        migration = new V2Migration(RevolvingCreditLine(address(0)), otherRevolvingCreditLineInstance);

        vm.expectRevert(IMigration.MIG_ZERO_INPUT.selector);
        migration = new V2Migration(revolvingCreditLineInstance, RevolvingCreditLine(address(0)));
    }

    function testTokensMismatchRevert() public {
        V2Migration migration;

        vm.expectRevert(IMigration.MIG_MISMATCHED_TOKENS.selector);
        migration = new V2Migration(revolvingCreditLineInstance, otherTokenRevolvingCreditLineInstance);
    }

    function testSuccessfulMigration(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, minDepositAmount * 2, HUNDRED_BILLION);

        V2Migration migration = new V2Migration(revolvingCreditLineInstance, otherRevolvingCreditLineInstance);

        bytes32 OPERATOR_ROLE = rolesManager.OPERATOR_ROLE();
        vm.startPrank(governance);
        rolesManager.grantRole(OPERATOR_ROLE, address(migration));
        CentralRolesManager otherRolesManager = CentralRolesManager(
            address(otherRevolvingCreditLineInstance.getRolesManager())
        );
        otherRolesManager.linkContractToPool(address(otherRevolvingCreditLineInstance), uniquePoolIdentifier);
        otherRolesManager.grantRole(LENDER_ALLOWER_ROLE, governance);
        otherRolesManager.grantRole(LENDER_ROLE, address(migration));
        otherRolesManager.grantRole(LENDER_ROLE, lenderOne);
        vm.stopPrank();

        vm.startPrank(lenderOne, lenderOne);
        revolvingCreditLineInstance.deposit(_5p, depositAmount, lenderOne);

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
        revolvingCreditLineInstance.approve(address(migration), 0);
        vm.recordLogs();
        migration.migrate(0);
        vm.stopPrank();

        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertWithdrawnEventApprox({
            eventIndex: 6,
            expectedPositionId: 0,
            expectedAmountToWithdraw: type(uint256).max,
            expectedReceivedAmount: depositAmount - depositAmount.mul(withdrawalFeesRate),
            expectedWithdrawalFees: depositAmount.mul(withdrawalFeesRate),
            entries: entries
        });
        assertDepositedEvent({
            eventIndex: 12,
            expectedPositionId: 0,
            expectedReceiver: lenderOne,
            expectedAmount: depositAmount - depositAmount.mulUp(withdrawalFeesRate),
            expectedRate: _5p,
            expectedEpochId: 0,
            entries: entries
        });

        setRclAddress(address(otherRevolvingCreditLineInstance));

        assertPositionState({
            expectedPosition: DataTypes.Position({
                baseDeposit: depositAmount - depositAmount.mul(withdrawalFeesRate),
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
}
