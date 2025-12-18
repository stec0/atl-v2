# Atlendis Pool Invariants

## State invariants

### Currently implemented

- #### Ticks:

  - For every tick (`Tick.currentEpochId`) >= (`Tick.loanStartEpochId`)
  - For every tick (`currentLoan.id`) >= (` Tick.latestLoanId`)

- #### Epochs:

  - For every epoch (`Epoch.borrowed`) <= (`Epoch.deposited`)

### To be implemented

## Ghost variables to state invariants

- #### Ticks:
  - For every tick (`Tick.baseEpochsAmounts.positionsCount`) +(`Tick.newEpochsAmounts.positionsCount`)+(`Tick.detachedAmounts.positionsCount`) == (All minted positions - all burned positions - none burned opted out positions)

## Conditional invariants

- #### Miscellaneous:
  - Given no ongoing loan (currentLoan.maturity == 0) -> (sum of all positions value) == sum of ticks available amounts
