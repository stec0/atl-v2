// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../Setup.sol';
import './UnboundedHandler.sol';

contract UnboundedInvariantsRclTest is Setup {
    function setUp() public override {
        super.setUp();
        targetContract(unboundedHandler);

        /// @dev add some initial deposits to increase succefull interactions with rcl
        for (uint256 i = 0; i <= 9; i++) {
            UnboundedHandler(unboundedHandler).deposit(1000 * ONE, i);
        }
    }

    // Invariant: For every tick (`Tick.currentEpochId`) >= (`Tick.latestLoanId`)
    /// forge-config: invariants.invariant.runs = 100
    /// forge-config: invariants.invariant.fail-on-revert = false
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_Tick_CurrentEpochId_Ge_Tick_LatestLoanId() external view {
        uint256 currentRate = _5p;
        while (currentRate <= _15p) {
            uint256 currentEpochId;
            uint256 latestLoanId;
            (, currentEpochId, latestLoanId, , , , , ) = revolvingCreditLineInstance.ticks(currentRate);
            (, uint256 loanStartEpochId) = revolvingCreditLineInstance.getTickLoanData(currentRate, latestLoanId);
            assert(currentEpochId >= loanStartEpochId);
            currentRate += _1p;
        }
    }

    // Invariant: For every epoch (`Epoch.borrowed`) <= (`Epoch.deposited`)
    /// forge-config: invariants.invariant.runs = 100
    /// forge-config: invariants.invariant.fail-on-revert = false
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_Epoch_Borrowed_Ge_Deposited() external view {
        uint256 currentRate = _5p;
        while (currentRate <= _15p) {
            (, uint256 currentEpochId, , , , , , ) = revolvingCreditLineInstance.ticks(currentRate);
            for (uint256 epochId = 0; epochId <= currentEpochId; epochId++) {
                (uint256 deposited, uint256 borrowed, , , , , ) = revolvingCreditLineInstance.getEpoch(
                    currentRate,
                    epochId
                );
                assert(borrowed <= deposited);
            }
            currentRate += _1p;
        }
    }

    // Invariant: For every epoch (`currentLoan.id`) >= (` Tick.latestLoanId`)
    /// forge-config: invariants.invariant.runs = 100
    /// forge-config: invariants.invariant.fail-on-revert = false
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_CurrentLoanId_Ge_Tick_LatestLoanId() external view {
        uint256 currentRate = _5p;
        (uint256 currentLoanId, , , , , , ) = revolvingCreditLineInstance.currentLoan();
        while (currentRate <= _15p) {
            (, , uint256 latestLoanId, , , , , ) = revolvingCreditLineInstance.ticks(currentRate);
            assert(currentLoanId >= latestLoanId);
            currentRate += _1p;
        }
    }

    /// @dev `invariant_call_summary` functions are not invariants,
    /// they are used to illustrate how the probability distribution of function calls within a given invariant test works.
    /// forge-config: invariants.invariant.runs = 100
    /// forge-config: invariants.invariant.fail-on-revert = false
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_call_summary() external view {
        console2.log('\nCall Summary\n');
        console2.log('unbounded.deposit', UnboundedHandler(unboundedHandler).numCalls('unbounded.deposit') - 10);
        console2.log('unbounded.updateRate', UnboundedHandler(unboundedHandler).numCalls('unbounded.updateRate'));
        console2.log('unbounded.fullWithdraw', UnboundedHandler(unboundedHandler).numCalls('unbounded.fullWithdraw'));
        console2.log(
            'unbounded.partialWithdraw',
            UnboundedHandler(unboundedHandler).numCalls('unbounded.partialWithdraw')
        );
        console2.log('unbounded.detach', UnboundedHandler(unboundedHandler).numCalls('unbounded.detach'));
        console2.log('unbounded.optOut', UnboundedHandler(unboundedHandler).numCalls('unbounded.optOut'));
        console2.log('unbounded.partialExit', UnboundedHandler(unboundedHandler).numCalls('unbounded.partialExit'));
        console2.log('unbounded.fullExit', UnboundedHandler(unboundedHandler).numCalls('unbounded.fullExit'));
        console2.log('unbounded.borrow', UnboundedHandler(unboundedHandler).numCalls('unbounded.borrow'));
        console2.log('unbounded.repay', UnboundedHandler(unboundedHandler).numCalls('unbounded.repay'));
        console2.log('------------------');
        console2.log(
            'Sum',
            UnboundedHandler(unboundedHandler).numCalls('unbounded.deposit') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.updateRate') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.fullWithdraw') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.partialWithdraw') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.detach') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.optOut') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.partialExit') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.fullExit') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.borrow') +
                UnboundedHandler(unboundedHandler).numCalls('unbounded.repay') -
                10
        );
    }
}
