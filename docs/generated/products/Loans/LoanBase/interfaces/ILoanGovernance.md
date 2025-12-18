# ILoanGovernance

*Atlendis Labs*

> ILoanGovernance

Interface of the Loan Governance module contract         It is in charge of the governance part of the contract         In details:           - manage borrowers,           - enable origination phase,           - able to cancel loan or default.          Extended by the LoanBase contract



## Methods

### cancelLoan

```solidity
function cancelLoan(bool redistributeCancelFee) external nonpayable
```

Cancel the loan



#### Parameters

| Name | Type | Description |
|---|---|---|
| redistributeCancelFee | bool | Boolean deciding whether the cancel fees gets redistributed to lenders or not Emits a {LoanOriginationCancelled} event |

### cancelTimelock

```solidity
function cancelTimelock() external nonpayable
```

Cancel a timelock Emits a {TimelockCancelled} event




### enableOriginationPhase

```solidity
function enableOriginationPhase() external nonpayable
```

Enable the origination phase Emits a {OriginationPhaseEnabled} event




### executeTimelock

```solidity
function executeTimelock() external nonpayable
```

Execute a ready timelock Emits a {TimelockExecuted} event




### getTimelock

```solidity
function getTimelock() external view returns (struct LoanTimelock timelock)
```

Retrieve the current timelock




#### Returns

| Name | Type | Description |
|---|---|---|
| timelock | LoanTimelock | The current timelock, may be empty |

### setFeesController

```solidity
function setFeesController(contract ICentralFeesController feesController) external nonpayable
```

Set the fees controller contract address



#### Parameters

| Name | Type | Description |
|---|---|---|
| feesController | contract ICentralFeesController | Address of the fees controller Emits a {FeesControllerSet} event |

### startNonStandardProcedure

```solidity
function startNonStandardProcedure(address recipient, uint256 delay) external nonpayable
```

Start a rescue procedure by initiating a timelock



#### Parameters

| Name | Type | Description |
|---|---|---|
| recipient | address | Address to which the funds will be sent |
| delay | uint256 | Timelock delay Emits a {NonStandardProcedureStarted} event |

### toggleEarlyRepayEnabled

```solidity
function toggleEarlyRepayEnabled() external nonpayable
```

Toggles earlyRepayEnabled Emits a {EarlyRepayEnabled} event




### updateMinDepositAmount

```solidity
function updateMinDepositAmount(uint256 minDepositAmount) external nonpayable
```

Update the minimum deposit amount



#### Parameters

| Name | Type | Description |
|---|---|---|
| minDepositAmount | uint256 | New value of the minimum deposit amount Emits a {MinDepositAmountUpdated} event |

### withdrawFees

```solidity
function withdrawFees() external nonpayable
```

Withdraw fees to the fees controller Emits a {FeesWithdrawn} event






## Events

### CancelFeeDistributedInTick

```solidity
event CancelFeeDistributedInTick(uint256 rate, uint256 cancellationFee)
```

Emitted when part of the cancellation fee is distributed in a tick



#### Parameters

| Name | Type | Description |
|---|---|---|
| rate  | uint256 | Rate of the tick |
| cancellationFee  | uint256 | Amount of fee distributed in tick |

### EarlyRepayEnabled

```solidity
event EarlyRepayEnabled(bool earlyRepayEnabled)
```

Emitted when the the earlyRepayEnabled is toggled



#### Parameters

| Name | Type | Description |
|---|---|---|
| earlyRepayEnabled  | bool | undefined |

### FeesControllerSet

```solidity
event FeesControllerSet(address feesController)
```

Emitted when the fees controller is set



#### Parameters

| Name | Type | Description |
|---|---|---|
| feesController  | address | Address of the fees controller |

### FeesWithdrawn

```solidity
event FeesWithdrawn(uint256 fees)
```

Emitted when fees are withdrawn to the fees controller



#### Parameters

| Name | Type | Description |
|---|---|---|
| fees  | uint256 | Amount of fees withdrawn to the fees controller |

### LoanOriginationCancelled

```solidity
event LoanOriginationCancelled(address contractAddress, uint256 remainingEscrow)
```

Cancel the loan and consume the escrow in fees



#### Parameters

| Name | Type | Description |
|---|---|---|
| contractAddress  | address | Address of the contract |
| remainingEscrow  | uint256 | Remaining amount in escrow after fees distribution |

### MinDepositAmountUpdated

```solidity
event MinDepositAmountUpdated(uint256 minDepositAmount)
```

Emitted when the minimum deposit amount has been updated



#### Parameters

| Name | Type | Description |
|---|---|---|
| minDepositAmount  | uint256 | Updated value of the minimum deposit amount |

### NonStandardProcedureStarted

```solidity
event NonStandardProcedureStarted(address recipient, uint256 delay)
```

Emitted when a non standard case mitigation procedure has started



#### Parameters

| Name | Type | Description |
|---|---|---|
| recipient  | address | Recipient address of the unborrowed funds |
| delay  | uint256 | Timelock delay |

### NonStandardRepaymentProcedureStarted

```solidity
event NonStandardRepaymentProcedureStarted(address nonStandardRepaymentModule, uint256 delay)
```

Emitted when a non standard repayment procedure is started



#### Parameters

| Name | Type | Description |
|---|---|---|
| nonStandardRepaymentModule  | address | Address of the non standard repayment module contract |
| delay  | uint256 | Timelock delay |

### OriginationPhaseEnabled

```solidity
event OriginationPhaseEnabled(address contractAddress)
```

Emitted when the origination phase has started



#### Parameters

| Name | Type | Description |
|---|---|---|
| contractAddress  | address | Address of the contract |

### RescueProcedureStarted

```solidity
event RescueProcedureStarted(address recipient, uint256 delay)
```

Emitted when a rescue procedure has started



#### Parameters

| Name | Type | Description |
|---|---|---|
| recipient  | address | Recipient address of the withdrawable funds |
| delay  | uint256 | Timelock delay |

### TimelockCancelled

```solidity
event TimelockCancelled()
```

Emitted when a timelock has been cancelled




### TimelockExecuted

```solidity
event TimelockExecuted(uint256 transferredAmount)
```

Emitted when a timelock has been executed



#### Parameters

| Name | Type | Description |
|---|---|---|
| transferredAmount  | uint256 | undefined |



## Errors

### TIMELOCK_ALREADY_EXECUTED

```solidity
error TIMELOCK_ALREADY_EXECUTED()
```

Thrown when trying to interact with an already executed timelock




### TIMELOCK_ALREADY_INITIATED

```solidity
error TIMELOCK_ALREADY_INITIATED()
```

Thrown when trying to interact with an already initiated timelock




### TIMELOCK_DELAY_TOO_SMALL

```solidity
error TIMELOCK_DELAY_TOO_SMALL()
```

Thrown when the input delay for a timelock is too small




### TIMELOCK_INEXISTANT

```solidity
error TIMELOCK_INEXISTANT()
```

Thrown when trying to interact with inexistant timelock




### TIMELOCK_NOT_READY

```solidity
error TIMELOCK_NOT_READY()
```

Thrown when trying to interact with an already executed timelock





