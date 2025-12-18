// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

contract GasMeasurementMultipleTicksExit is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 startRate;
        uint256 depositsCount;
        uint256 exitAmount;
        uint256 depositAmount;
    }

    uint256 startBalance = 1e9 * ONE;
    ActionData actionData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            startRate: ONE / 10,
            depositsCount: 20,
            exitAmount: 950000 * ONE,
            depositAmount: 1e5 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.exitAmount,
            rate: actionData.startRate,
            lender: lenderOne,
            rcl: rclAddress
        });
        for (uint256 i = 0; i < actionData.depositsCount; i++) {
            depositInTick({
                token: token,
                amount: actionData.depositAmount,
                rate: actionData.startRate + ((i + 1) * ONE) / 100,
                lender: lenderOne,
                rcl: rclAddress
            });
        }

        skip(2 hours);

        // Borrower borrows all liqudiity
        borrowFromRcl({amount: actionData.exitAmount, borrower: borrower, rcl: rclAddress});

        skip(10 weeks);

        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});
        exit({lender: lenderOne, rcl: rclAddress, positionId: 1});

        // Borrower repays
        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: 2 * (actionData.exitAmount + actionData.depositsCount * actionData.depositAmount)
        });

        for (uint256 i = 1; i < actionData.depositsCount; i++) {
            withdraw({lender: lenderOne, rcl: rclAddress, positionId: i + 1});
        }

        assertEmptyCustodian(custodian, 10);
    }
}
