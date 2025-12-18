// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

contract GasMeasurementMultipleTicksBorrow is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 startRate;
        uint256 depositsCount;
        uint256 depositAmount;
    }

    uint256 startBalance = 1e9 * ONE;
    ActionData actionData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({startRate: ONE / 10, depositsCount: 20, depositAmount: 1e5 * ONE});

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);
    }

    function test() external {
        // Deposit in three new ticks
        for (uint256 i = 0; i < actionData.depositsCount; i++) {
            depositInTick({
                token: token,
                amount: actionData.depositAmount,
                rate: actionData.startRate + (i * ONE) / 100,
                lender: lenderOne,
                rcl: rclAddress
            });
        }

        skip(2 hours);

        // Borrower borrows all liqudiity
        borrowFromRcl({
            amount: actionData.depositsCount * actionData.depositAmount,
            borrower: borrower,
            rcl: rclAddress
        });

        skip(10 weeks);

        // Borrower repays
        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: 2 * actionData.depositsCount * actionData.depositAmount
        });

        for (uint256 i = 0; i < actionData.depositsCount; i++) {
            withdraw({lender: lenderOne, rcl: rclAddress, positionId: i});
        }

        assertEmptyCustodian(custodian, 100);
    }
}
