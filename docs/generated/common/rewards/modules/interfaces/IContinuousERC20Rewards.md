# IContinuousERC20Rewards

*Atlendis Labs*

> IContinuousERC20Rewards

Interface of the Continuous ERC20 Rewards module contract         This module is controlled by a rewards manager.         The available rewards are ERC20 tokens. The available rewards to be distributed must be sent to the contract before any staking.         The module will release a configured amount of rewards per second based on a controlled distribution rate, the rewards is then distributed to staked positions.         The rewards are collected at each user action.         An earnings per deposit variable is initialized at zero and represents how much rewards one unit of deposit at initialisation is entitled to.         It is updated at each rewards collection based on the newly generated rewards and the total deposits.         Rewards of a staked position are computed based on the staked position deposit, the earnings per deposit at staking time and the current earnings per deposit.         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.         The governance can update the distribution rate at any time.         The governance can empty the contract balance that is not allocated to staked positions at any time.



## Methods

### allowsUpdateRate

```solidity
function allowsUpdateRate() external view returns (bool isUpdateRateAllowed)
```

Indicates whether or not the module is compatible with position rate update




#### Returns

| Name | Type | Description |
|---|---|---|
| isUpdateRateAllowed | bool | Boolean indicating the result |

### claimRewards

```solidity
function claimRewards(uint256 positionId, address owner) external nonpayable
```

Forward the rewards claim associated to a staked position at the module level         Only the Rewards Manager is able to trigger this method



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |
| owner | address | Owner of the staked position Emits a {RewardsClaimed} event. The params of the event varies according to the module type. |

### collectRewards

```solidity
function collectRewards() external nonpayable
```

Collect the rewards since last update and distribute them to staked positions Emits a {RewardsCollected} event. The params of the event varies according to the module type.




### disable

```solidity
function disable(address unallocatedRewardsRecipient) external nonpayable
```

Disable the module         Only the Rewards Manager is able to trigger this method



#### Parameters

| Name | Type | Description |
|---|---|---|
| unallocatedRewardsRecipient | address | Recipient address of the unallocated rewards Emits a {ModuleDisabled} event |

### disabled

```solidity
function disabled() external view returns (bool)
```

Return wheter or not the module is disabled




#### Returns

| Name | Type | Description |
|---|---|---|
| _0 | bool | _ True if the module is disabled, false otherwise |

### empty

```solidity
function empty(address recipient) external nonpayable
```

Transfer the unallocated ERC20 balance of the contract to a recipient



#### Parameters

| Name | Type | Description |
|---|---|---|
| recipient | address | Recipient address Emits a {Emptied} event |

### getRewards

```solidity
function getRewards(uint256 positionId) external view returns (uint256 positionRewards)
```

Retrieve the rewards associated to a staked position



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |

#### Returns

| Name | Type | Description |
|---|---|---|
| positionRewards | uint256 | Rewards associated to the staked position in rewards token decimals |

### isStaked

```solidity
function isStaked(uint256 positionId) external view returns (bool)
```

Retrieve if a position is staked with respect to a module



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |

#### Returns

| Name | Type | Description |
|---|---|---|
| _0 | bool | _ True if the position is staked with respect to the module, false otherwise |

### stake

```solidity
function stake(uint256 positionId, address owner, uint256 rate, uint256 positionValue) external nonpayable
```

Stake a position at the module level         The method is idempotent         Only the Rewards Manager is able to trigger this method



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the staked position |
| owner | address | Owner of the staked position |
| rate | uint256 | Rate of the underlying position in pool token decimals |
| positionValue | uint256 | Value of the underlying position in pool token decimals Emits a {PositionStaked}. The params of the event varies according to the module type and is therefore not specified here but in the actual implementation&#39;s interface. |

### supportsInterface

```solidity
function supportsInterface(bytes4 interfaceId) external view returns (bool)
```



*Returns true if this contract implements the interface defined by `interfaceId`. See the corresponding https://eips.ethereum.org/EIPS/eip-165#how-interfaces-are-identified[EIP section] to learn more about how these ids are created. This function call must use less than 30 000 gas.*

#### Parameters

| Name | Type | Description |
|---|---|---|
| interfaceId | bytes4 | undefined |

#### Returns

| Name | Type | Description |
|---|---|---|
| _0 | bool | undefined |

### unstake

```solidity
function unstake(uint256 positionId, address owner) external nonpayable
```

Forward the unstaking of a position at the module level         Only the Rewards Manager is able to trigger this method



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the position |
| owner | address | Owner of the staked position Emits a {PositionUnstaked} event. The params of the event varies according to the module type. |

### updateDistributedAmountPerYear

```solidity
function updateDistributedAmountPerYear(uint256 distributedAmountPerYear) external nonpayable
```

Update the distributed amount of rewards per year



#### Parameters

| Name | Type | Description |
|---|---|---|
| distributedAmountPerYear | uint256 | Value of the new distributed amount of rewards per year in rewards token precision Emits a {DistributedAmountPerYearUpdated} event |



## Events

### DistributedAmountPerYearUpdated

```solidity
event DistributedAmountPerYearUpdated(uint256 distributedAmountPerYear)
```

Emitted when the distributed amount of rewards per year has been updated



#### Parameters

| Name | Type | Description |
|---|---|---|
| distributedAmountPerYear  | uint256 | Value of the new distributed amount of rewards per year in rewards token precision |

### Emptied

```solidity
event Emptied(address recipient, uint256 amount)
```

Emitted when the contract balance has been emptied



#### Parameters

| Name | Type | Description |
|---|---|---|
| recipient  | address | Recipient address |
| amount  | uint256 | Transferred amount in rewards token decimals |

### ModuleDisabled

```solidity
event ModuleDisabled(address unallocatedRewardsRecipient, uint256 unallocatedRewards)
```

Emitted when the module is disabled



#### Parameters

| Name | Type | Description |
|---|---|---|
| unallocatedRewardsRecipient  | address | undefined |
| unallocatedRewards  | uint256 | undefined |

### PositionStaked

```solidity
event PositionStaked(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue)
```

Emitted when a position has been staked



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| rate  | uint256 | Rate of the position in pool token decimals |
| positionValue  | uint256 | Value of the position at staking time in pool token decimals |

### PositionUnstaked

```solidity
event PositionUnstaked(uint256 indexed positionId, address indexed owner, uint256 positionRewards)
```

Emitted when a position has been unstaked



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| positionRewards  | uint256 | Value of the position rewards in rewards token decimals |

### RewardsClaimed

```solidity
event RewardsClaimed(uint256 indexed positionId, address indexed owner, uint256 positionRewards)
```

Emitted when rewards of a staked position has been claimed



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| positionRewards  | uint256 | Value of the position rewards in rewards token decimals |

### RewardsCollected

```solidity
event RewardsCollected(uint256 pendingRewards, uint256 earningsPerDeposit)
```

Emitted when rewards are colleted



#### Parameters

| Name | Type | Description |
|---|---|---|
| pendingRewards  | uint256 | Amount of rewards to be collected in rewards token decimals |
| earningsPerDeposit  | uint256 | Value of the computed earning per deposit ratio in RAY |



## Errors

### ALREADY_DISABLED

```solidity
error ALREADY_DISABLED()
```

Thrown when the module is already disabled




### INVALID_ZERO_RATE

```solidity
error INVALID_ZERO_RATE()
```

Thrown when a value of zero has been given for the rate




### UNAUTHORIZED

```solidity
error UNAUTHORIZED(address actualAddress, address expectedAddress)
```

Thrown when the sender is not the expected one



#### Parameters

| Name | Type | Description |
|---|---|---|
| actualAddress | address | Address of the sender |
| expectedAddress | address | Expected address |


