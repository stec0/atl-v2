# ILoanBorrower

*Atlendis Labs*

> ILoanBorrower

Interface of the LoanBorrower module contract         It exposes the available methods for permissioned borrowers.



## Methods

### borrow

```solidity
function borrow(uint256 amount, address to) external nonpayable
```

Borrow against the order book state



#### Parameters

| Name | Type | Description |
|---|---|---|
| amount | uint256 | Amount to borrow |
| to | address | Address to which the loaned amount is transferred Emits a {Borrowed} event |

### enableBookBuildingPhase

```solidity
function enableBookBuildingPhase() external nonpayable
```

Enable the book building phase by depositing in escrow the cancellation fee amount of tokens Emits a {BookBuildingPhaseEnabled} event




### getMaturity

```solidity
function getMaturity() external view returns (uint256 maturity)
```

Retrieve the current maturity




#### Returns

| Name | Type | Description |
|---|---|---|
| maturity | uint256 | The current maturity |

### repay

```solidity
function repay() external nonpayable
```

Repay an ongoing loan

*Depending on the loan type, repayment can be only principal or both principal and interests*


### withdrawRemainingEscrow

```solidity
function withdrawRemainingEscrow(address to) external nonpayable
```

Withdraw the remaining escrow



#### Parameters

| Name | Type | Description |
|---|---|---|
| to | address | Address to which the remaining escrow amount is transferred Emits a {EscrowWithdrawn} event |



## Events

### Borrowed

```solidity
event Borrowed(address indexed borrower, uint256 borrowedAmount, uint256 borrowingFee, uint256 cancellationFeeEscrow)
```

Emitted when a borrow has been made         The transferred amount is given by borrowedAmount + cancellationFeeEscrow - borrowingFee



#### Parameters

| Name | Type | Description |
|---|---|---|
| borrower `indexed` | address | Address of the borrower |
| borrowedAmount  | uint256 | Borrowed amount |
| borrowingFee  | uint256 | Borrowing fee |
| cancellationFeeEscrow  | uint256 | Cancelation fee at borrow time |

### EscrowWithdrawn

```solidity
event EscrowWithdrawn(address indexed contractAddress, uint256 amount)
```

Emitted when the remaining cancellation fee has been withdrawn



#### Parameters

| Name | Type | Description |
|---|---|---|
| contractAddress `indexed` | address | undefined |
| amount  | uint256 | Withdrawn remaining cancellation fee amount |

### PaymentMade

```solidity
event PaymentMade(address indexed borrower, uint256 numberOfPaymentsMade, uint256 paidAmount, uint256 repayFee)
```

Emitted when a payment has been made



#### Parameters

| Name | Type | Description |
|---|---|---|
| borrower `indexed` | address | Address of the borrower |
| numberOfPaymentsMade  | uint256 | Total number of payments made during the action |
| paidAmount  | uint256 | Total amount of all payments made during the action |
| repayFee  | uint256 | Amount of fee taken |

### PrincipalRepaid

```solidity
event PrincipalRepaid(address indexed borrower, uint256 repaidAmount, uint256 repayFee)
```

Emitted when a loan has been repaid         Total paid amount by borrower is given by repaidAmount + atlendisFee



#### Parameters

| Name | Type | Description |
|---|---|---|
| borrower `indexed` | address | Address of the borrower |
| repaidAmount  | uint256 | Repaid amount |
| repayFee  | uint256 | Amount of fee taken |

### TickBorrowed

```solidity
event TickBorrowed(uint256 rate, uint256 borrowedAmount, uint256 remainingAmountToBorrow, uint256 singleCouponPaymentAmount, uint256 repaymentEarningsPart)
```

Emitted when a tick has been borrowed



#### Parameters

| Name | Type | Description |
|---|---|---|
| rate  | uint256 | Rate of the tick |
| borrowedAmount  | uint256 | Borrowed amount in the tick |
| remainingAmountToBorrow  | uint256 | Remaining amount to borrow |
| singleCouponPaymentAmount  | uint256 | Amount of a single coupon payment |
| repaymentEarningsPart  | uint256 | Part of earnings of the payment |

### TickRepaid

```solidity
event TickRepaid(uint256 rate, uint256 repaidAmount, uint256 fees)
```

Emitted when a tick has been repaid



#### Parameters

| Name | Type | Description |
|---|---|---|
| rate  | uint256 | Rate of the tick |
| repaidAmount  | uint256 | Repaid amount that goes to the tick |
| fees  | uint256 | Amount of fee taken |



