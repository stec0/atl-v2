# ILoanLender

*Atlendis Labs*

> ILoanLender

Interface of the LoanLender module contract         It exposes the available methods for the lenders



## Methods

### deposit

```solidity
function deposit(uint256 rate, uint256 amount, address to) external nonpayable returns (uint256 positionId)
```

Deposit amount of tokens at a chosen rate



#### Parameters

| Name | Type | Description |
|---|---|---|
| rate | uint256 | Chosen rate at which the funds can be borrowed |
| amount | uint256 | Deposited amount of tokens |
| to | address | Recipient address for the position associated to the deposit |

#### Returns

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position Emits a {Deposited} event |

### updateRate

```solidity
function updateRate(uint256 positionId, uint256 newRate) external nonpayable
```

Update a position rate



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | The ID of the position |
| newRate | uint256 | The new rate of the position Emits a {RateUpdated} event |

### withdraw

```solidity
function withdraw(uint256 positionId) external nonpayable
```

Withdraw the position fully



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position Emits a {Withdrawn} event |

### withdraw

```solidity
function withdraw(uint256 positionId, uint256 amount) external nonpayable
```

Withdraw any amount up to the full position deposited amount

*Can only be used during the*

#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |
| amount | uint256 | Amount to withdraw Emits a {PartiallyWithdrawn} event |



## Events

### Deposited

```solidity
event Deposited(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 amount)
```

Emitted when a deposit has been made



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position associated to the deposit |
| owner `indexed` | address | Address of the position owner |
| rate  | uint256 | Chosen rate at which the funds can be borrowed |
| amount  | uint256 | Deposited amount |

### PartiallyWithdrawn

```solidity
event PartiallyWithdrawn(uint256 indexed positionId, address indexed owner, uint256 amount)
```

Emitted when a partial withdraw has been made



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the position owner |
| amount  | uint256 | Withdrawn amount |

### RateUpdated

```solidity
event RateUpdated(uint256 indexed positionId, address indexed owner, uint256 oldRate, uint256 newRate)
```

Emitted when a rate has been updated



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the position owner |
| oldRate  | uint256 | Previous rate |
| newRate  | uint256 | Updated rate |

### Withdrawn

```solidity
event Withdrawn(uint256 indexed positionId, address indexed owner, uint256 amount)
```

Emitted when a withdraw has been made



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the position owner |
| amount  | uint256 | Withdrawn amount |



