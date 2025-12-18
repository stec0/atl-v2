// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';

import './RevolvingCreditLineDeployment.sol';

contract GasMeasurementSingleTickDetachOptOut is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rate;
        uint256 depositsCount;
        uint256 depositAmount;
    }

    uint256 startBalance = 1e9 * ONE;
    ActionData actionData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({rate: ONE / 10, depositsCount: 20, depositAmount: 1e5 * ONE});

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
                rate: actionData.rate,
                lender: lenderOne,
                rcl: rclAddress
            });
        }

        skip(2 hours);

        // Borrower borrows all liqudiity
        borrowFromRcl({
            amount: (actionData.depositsCount * actionData.depositAmount) / 2,
            borrower: borrower,
            rcl: rclAddress
        });

        for (uint256 i = 0; i < actionData.depositsCount / 2; i++) {
            detach({lender: lenderOne, rcl: rclAddress, positionId: i});
            optOut({lender: lenderOne, rcl: rclAddress, positionId: i});
        }

        for (uint256 i = actionData.depositsCount / 2; i < actionData.depositsCount; i++) {
            optOut({lender: lenderOne, rcl: rclAddress, positionId: i});
            detach({lender: lenderOne, rcl: rclAddress, positionId: i});
        }

        skip(10 weeks);

        // Borrower repays
        repay({
            borrower: borrower,
            rcl: rclAddress,
            token: token,
            amount: actionData.depositsCount * actionData.depositAmount
        });

        for (uint256 i = 0; i < actionData.depositsCount; i++) {
            withdraw({lender: lenderOne, rcl: rclAddress, positionId: i});
        }

        assertEmptyCustodian(custodian, 100);
    }
}
