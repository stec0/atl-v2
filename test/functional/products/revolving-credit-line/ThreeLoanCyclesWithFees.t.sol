// SPDX-License-Identifier: AGPL-3.0
pragma solidity 0.8.13;

import 'src/common/custodian/PoolCustodian.sol';
import './RevolvingCreditLineDeployment.sol';

contract ThreeLoanCyclesWithFees is RevolvingCreditLineDeployment {
    using FixedPointMathLib for uint256;

    struct ActionData {
        uint256 rateOne;
        uint256 rateTwo;
        uint256 rateThree;
        uint256 smallDeposit;
        uint256 regularDeposit;
        uint256 largeDeposit;
        uint256 borrow;
    }

    uint256 startBalance;
    ActionData actionData;

    function setUp() public override {
        super.setUp();
        FixedPointMathLib.setDenominator(ONE);
        actionData = ActionData({
            rateOne: (10 * ONE) / 100,
            rateTwo: (11 * ONE) / 100,
            rateThree: (20 * ONE) / 100,
            smallDeposit: 5e6 * ONE,
            regularDeposit: 10e6 * ONE,
            largeDeposit: 15e6 * ONE,
            borrow: 10e6 * ONE
        });

        // top up balances
        startBalance = 1e9 * ONE;
        fundAccount(token, lenderOne, startBalance);
        fundAccount(token, lenderTwo, startBalance);
        fundAccount(token, lenderThree, startBalance);
        fundAccount(token, lenderFour, startBalance);
        fundAccount(token, borrower, startBalance);
        fundAccount(token, custodian, 0);

        uint256 withdrawalFeesRate = ONE / 1000;
        uint256 exitFeesInflectionThreshold = (8 * ONE) / 10;
        uint256 exitFeesMinRate = 0;
        uint256 exitFeesInflectionRate = (8 * ONE) / 100;
        uint256 exitFeesMaxRate = ONE / 10;
        uint256 borrowingFeesRate = ONE / 100;
        uint256 interestFeesRate = ONE / 10;
        bytes memory feesControllerConfig = abi.encode(
            withdrawalFeesRate,
            exitFeesInflectionThreshold,
            exitFeesMinRate,
            exitFeesInflectionRate,
            exitFeesMaxRate,
            borrowingFeesRate,
            interestFeesRate
        );

        rclAddress = createPool('', feesControllerConfig, 'BorrowerA+RCL2');
    }

    function test() external {
        uint256 governanceStartOfTestBalance = token.balanceOf(governance);

        /*//////////////////////////////////////////////////////////////
                                    CYCLE 1
            - Lenders 1, 2 and 3 deposit
            - Lenders 1 and 2 positions get borrowed
            - Lenders 1 and 2 exit in Lenders 3 and 4 new positions
            - Loan is repaid
            - Lender 3 withdraws positions that were never borrowed
            - Governance withdraws fees
        //////////////////////////////////////////////////////////////*/
        depositInTick({
            token: token,
            amount: actionData.smallDeposit,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        allowBorrowerAndRepayerForPool({
            governance: governance,
            borrower: borrower,
            rcl: rclAddress,
            poolId: 'BorrowerA+RCL2'
        });
        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: rclAddress});

        skip(1 weeks);
        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateOne,
            lender: lenderThree,
            rcl: rclAddress
        });
        skip(1 weeks);
        exit({lender: lenderOne, rcl: rclAddress, positionId: 0});

        skip(1 weeks);
        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateTwo,
            lender: lenderFour,
            rcl: rclAddress
        });
        skip(1 weeks);
        exit({lender: lenderTwo, rcl: rclAddress, positionId: 1});
        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        skip(6 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 11e6 * ONE});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 2});
        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 5});

        withdrawFees({governance: governance, rcl: rclAddress});
        assertTrue(token.balanceOf(governance) > governanceStartOfTestBalance);
        governanceStartOfTestBalance = token.balanceOf(governance);

        /*//////////////////////////////////////////////////////////////
                                    CYCLE 2
            - Lenders 1, 2 and 3 deposit
            - First tick gets borrowed, lender 3 exits
            - Second tick gets borrowed, lender 4 exits
            - Loan is repaid
        //////////////////////////////////////////////////////////////*/

        depositInTick({
            token: token,
            amount: actionData.regularDeposit,
            rate: actionData.rateOne,
            lender: lenderOne,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.largeDeposit,
            rate: actionData.rateTwo,
            lender: lenderTwo,
            rcl: rclAddress
        });
        depositInTick({
            token: token,
            amount: actionData.largeDeposit,
            rate: actionData.rateThree,
            lender: lenderThree,
            rcl: rclAddress
        });

        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: rclAddress});

        skip(1 weeks);
        exit({lender: lenderThree, rcl: rclAddress, positionId: 3});

        skip(4 weeks);
        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: rclAddress});

        skip(1 weeks);
        exit({lender: lenderFour, rcl: rclAddress, positionId: 4});

        skip(4 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 21e6 * ONE});

        withdrawFees({governance: governance, rcl: rclAddress});
        assertTrue(token.balanceOf(governance) > governanceStartOfTestBalance);
        governanceStartOfTestBalance = token.balanceOf(governance);

        // /*//////////////////////////////////////////////////////////////
        //                             CYCLE 3
        //     - First tick gets borrowed
        //     - Lender 3 exits a position that was never borrowed
        //     - Second tick gets borrowed
        //     - Loan is repaid
        //     - All positions are withdrawn
        //     - Governance withdraws fees
        // //////////////////////////////////////////////////////////////*/

        skip(1 weeks);
        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: rclAddress});

        withdraw({lender: lenderThree, rcl: rclAddress, positionId: 8});

        skip(5 weeks);
        borrowFromRcl({amount: actionData.borrow, borrower: borrower, rcl: rclAddress});

        skip(5 weeks);
        repay({borrower: borrower, rcl: rclAddress, token: token, amount: 21e6 * ONE});

        withdraw({lender: lenderOne, rcl: rclAddress, positionId: 6});
        withdraw({lender: lenderTwo, rcl: rclAddress, positionId: 7});

        assertTrue(feesController.getTotalFeesInPool(rclAddress) > 0);

        withdrawFees({governance: governance, rcl: rclAddress});
        assertTrue(token.balanceOf(governance) > governanceStartOfTestBalance);

        assertEmptyCustodian(custodian, 50);
    }
}
