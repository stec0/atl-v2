# ILoanState









## Methods

### BOOK_BUILDING_PERIOD_DURATION

```solidity
function BOOK_BUILDING_PERIOD_DURATION() external view returns (uint256 bookBuildingPeriodDuration)
```

Retrieve the book building period duration




#### Returns

| Name | Type | Description |
|---|---|---|
| bookBuildingPeriodDuration | uint256 | The book building period duration |

### LOAN_DURATION

```solidity
function LOAN_DURATION() external view returns (uint256 loanDuration)
```

Retrieve the loan duration




#### Returns

| Name | Type | Description |
|---|---|---|
| loanDuration | uint256 | The loan duration |

### getBookBuildingPhaseEndTimestamp

```solidity
function getBookBuildingPhaseEndTimestamp() external view returns (uint256 bookBuildingPhaseEndTimestamp)
```

Get the timestamp of the end of the book building phase




#### Returns

| Name | Type | Description |
|---|---|---|
| bookBuildingPhaseEndTimestamp | uint256 | The timestamp of the end of the book building phase |

### totalPaymentsCount

```solidity
function totalPaymentsCount() external view returns (uint256 totalPaymentsCount)
```

Retrieve the total payment count




#### Returns

| Name | Type | Description |
|---|---|---|
| totalPaymentsCount | uint256 | The total number of payments |



## Events

### BookBuildingPhaseEnabled

```solidity
event BookBuildingPhaseEnabled(address contractAddress, uint256 cancellationFeeEscrow)
```

Emitted when the book building phase has started



#### Parameters

| Name | Type | Description |
|---|---|---|
| contractAddress  | address | Address of the contract |
| cancellationFeeEscrow  | uint256 | undefined |



