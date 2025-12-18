// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/IPoolCustodian.sol';
import 'src/common/roles-manager/CentralRolesManager.sol';

import './RevolvingCreditLineDeployment.sol';

contract SimpleCycleRescue is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 deposit;
    }

    uint256 startBalance;
    ActionData actionData;
    address rescuedFundsRecipient;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: (10 * ONE) / 100,
            rateTwo: (11 * ONE) / 100,
            rateThree: (12 * ONE) / 100,
            deposit: 1e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        rescuedFundsRecipient = address(8972389724897389473982);
        vm.label(rescuedFundsRecipient, 'Rescued funds recipient');
    }

    function test() external {
        depositInTick({
            token: token,
            amount: actionData.deposit,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.deposit,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.deposit,
            rate: actionData.rateTwo,
            lender: lenderThree,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.deposit,
            rate: actionData.rateThree,
            lender: lenderFour,
            rcl: rclAddress
        });

        skip(1 weeks);

        startNonStandardProcedure(governance, rescuedFundsRecipient, rclAddress, 20 days);

        vm.roll(block.number + 60);
        skip(20 days);

        executeTimelock(governance, rclAddress);

        assertErc20Balance({
            expectedBalance: 4 * actionData.deposit,
            account: rescuedFundsRecipient,
            token: token,
            errorMargin: 0
        });

        assertEmptyCustodian(custodian, 5);
    }
}
