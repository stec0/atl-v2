# ILoan

*Atlendis Labs*

> ILoan





## Methods

### getCurrentAccruals

```solidity
function getCurrentAccruals() external nonpayable returns (uint256 currentAccruals)
```

Retrieves the current accruals of the ongoing loan




#### Returns

| Name | Type | Description |
|---|---|---|
| currentAccruals | uint256 | Current total accruals for the current loan |

### getPosition

```solidity
function getPosition(uint256 positionId) external view returns (address owner, uint256 rate, uint256 depositedAmount, enum PositionStatus status)
```

Retrieve the general high level information of a position



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |

#### Returns

| Name | Type | Description |
|---|---|---|
| owner | address | Owner of the position |
| rate | uint256 | Rate of the position |
| depositedAmount | uint256 | Base deposit of the position |
| status | enum PositionStatus | Current status of the position |

### getPositionCurrentValue

```solidity
function getPositionCurrentValue(uint256 positionId) external view returns (uint256 positionCurrentValue)
```

Retrieve the current overall value of the position, including both borrowed and withdrawable amounts



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |

#### Returns

| Name | Type | Description |
|---|---|---|
| positionCurrentValue | uint256 | Current value of the position |

### getPositionRepartition

```solidity
function getPositionRepartition(uint256 positionId) external view returns (uint256 withdrawable, uint256 borrowedAmount)
```

Retrieve the repartition between borrowed amount and withdrawable amount of the position



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |

#### Returns

| Name | Type | Description |
|---|---|---|
| withdrawable | uint256 | Amount that is not currently borrowed, and can be withdrawn |
| borrowedAmount | uint256 | Amount that is currently borrowed |

### totalBorrowed

```solidity
function totalBorrowed() external nonpayable returns (uint256 totalCurrentBorrowed)
```

Returns the total amount of principal borrowed




#### Returns

| Name | Type | Description |
|---|---|---|
| totalCurrentBorrowed | uint256 | Total amount borrowed |




