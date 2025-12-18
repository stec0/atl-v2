// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.13;

import '../Setup.sol';
import './BoundedHandler.sol';

contract BoundedInvariantsRclTest is Setup {
    function setUp() public override {
        super.setUp();
        targetContract(boundedHandler);
    }

    // Invariant: For every tick (`Tick.currentEpochId`) >= (`Tick.loanStartEpochId`)
    /// forge-config: invariants.invariant.runs = 10
    /// forge-config: invariants.invariant.fail-on-revert = true
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_Tick_CurrentEpochId_Ge_Tick_LatestLoanId() external useCurrentTimestamp {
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
    /// forge-config: invariants.invariant.fail-on-revert = true
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_Epoch_Borrowed_Ge_Deposited() external useCurrentTimestamp {
        uint256 currentRate = _5p;
        while (currentRate <= _15p) {
            (, uint256 currentEpochId, , , , , , ) = revolvingCreditLineInstance.ticks(currentRate);
            for (uint256 epochId = 0; epochId <= currentEpochId; epochId++) {
                (uint256 deposited, uint256 borrowed, , , , , ) = revolvingCreditLineInstance.getEpoch(
                    currentRate,
                    epochId
                );
                assert(borrowed <= (deposited + 10));
            }
            currentRate += _1p;
        }
    }

    /// @dev `invariant_call_summary` functions are not invariants,
    /// they are used to illustrate how the probability distribution of function calls within a given invariant test works.
    /// forge-config: invariants.invariant.runs = 100
    /// forge-config: invariants.invariant.fail-on-revert = true
    /// forge-config: invariants.invariant.depth = 1000
    function invariant_call_summary() external useCurrentTimestamp {
        console2.log('\nCall Summary\n');
        console2.log('bounded.deposit', BoundedHandler(boundedHandler).numCalls('bounded.deposit'));
        console2.log('bounded.updateRate', BoundedHandler(boundedHandler).numCalls('bounded.updateRate'));
        console2.log('bounded.fullWithdraw', BoundedHandler(boundedHandler).numCalls('bounded.fullWithdraw'));
        console2.log('bounded.partialWithdraw', BoundedHandler(boundedHandler).numCalls('bounded.partialWithdraw'));
        console2.log('bounded.detach', BoundedHandler(boundedHandler).numCalls('bounded.detach'));
        console2.log('bounded.optOut', BoundedHandler(boundedHandler).numCalls('bounded.optOut'));
        console2.log('bounded.partialExit', BoundedHandler(boundedHandler).numCalls('bounded.partialExit'));
        console2.log('bounded.fullExit', BoundedHandler(boundedHandler).numCalls('bounded.fullExit'));
        console2.log('bounded.borrow', BoundedHandler(boundedHandler).numCalls('bounded.borrow'));
        console2.log('bounded.repay', BoundedHandler(boundedHandler).numCalls('bounded.repay'));
        console2.log('------------------');
        console2.log(
            'Sum',
            BoundedHandler(boundedHandler).numCalls('bounded.deposit') +
                BoundedHandler(boundedHandler).numCalls('bounded.updateRate') +
                BoundedHandler(boundedHandler).numCalls('bounded.fullWithdraw') +
                BoundedHandler(boundedHandler).numCalls('bounded.partialWithdraw') +
                BoundedHandler(boundedHandler).numCalls('bounded.detach') +
                BoundedHandler(boundedHandler).numCalls('bounded.optOut') +
                BoundedHandler(boundedHandler).numCalls('bounded.partialExit') +
                BoundedHandler(boundedHandler).numCalls('bounded.fullExit') +
                BoundedHandler(boundedHandler).numCalls('bounded.borrow') +
                BoundedHandler(boundedHandler).numCalls('bounded.repay')
        );
    }
}
