## Overview of the setup for SBI

### `defineTestParameters` method

A dedicated setup has been implemented. The setup is an `abstract` contract and is based on a virtual method `defineTestParameters` that each test must implement.

The method `defineTestParameters` is the placeholder in order to return

- the pool parameters that will be used in order to create the SBI instance,
- the borrower object for the test,
- the list of lenders.

### Test storage and `deriveTestStorage` method

Given the three above quantities, quantities in the storage are derived in order to help on the test assertions, e.g.

- total deposited amount and deposited amount per tick,
- borrowed amount,
- escrowed amount.

The exact quantities can be found in the `test/functional/products/bullet-loan/Setup.sol` file and their computations in the `deriveTestStorage` method.

Additionally, the setup will fund the accounts with the proper amounts of tokens based on their configuration and label them.

Helpers methods have been added in the setup contract in order to access the various derived quantities, see

- `expectedTotalDepositedAmount`,
- `expectedEscrowedAmount`,
- `expectedBorrowedAmount`,
- `expectedBorrowingFee`,
- `expectedLenderBorrowedAmount`,
- `expectedLenderNonborrowedAmount`,
- `expectedRepaymentFee`.

These helpers are commonly used ones in the tests. Each test has then its dedicated helper in order to expect the proper quantities based on its scenario.

### Lender object

The lender object is the most complex one. It embeds actions that can be done at some point in the test, according to the test scenario.

```solidity
struct TestLender {
  // Index in the array - equal to the position ID for now
  uint256 index;
  // Address
  address account;
  // Rate of the position
  uint256 rate;
  // Amount to deposit in the Book Building phase in token precision
  uint256 amountToDeposit;
  // Amount to withdraw in the Book Building phase in token precision
  uint256 amountToWithdraw_BuildingPhase;
  // True if the non borrowed funds should be withdrawn in the issued phase
  bool shouldWithdrawNonborrowedFunds;
}
```

The goal of this complex object is to allow for non trivial test scenarios while keeping a quite simple programatic approach.

### Default scenarios

The setup contains a few basic scenarios and helper methods that are used in the tests. The goal of these scenarios is to gather common logic and validation that is happening in most of the tests.

As an example, the `inactive` and `book building` phase are similar for most of the tests and what happens next is the difference. This is why the methods `runInactivePhase_default` and `runBookBuildingPhase_default` are exposed from the setup.

These methods are meant for "standard scenarios". Obviously, if a test needs a different scenario on these phases, it is free to not use these methods.

Improvements on these methods are encouraged and would benefit all the tests.

### Writing a test

The setup is meant to simplify the test, if it does not help, do not use the setup.

If the setup is used, the developer is expected to implement the `defineTestParameters` method in order to define what are the various quantities and actors in the test.

The test can then be written using or not some of the exposed default scenarios. If specific logic needs to be operated, the test must implement on its side.
