# ICustodianRewards

*Atlendis Labs*

> ICustodianRewards

Interface of the Custodian Rewards module contract         This module is controlled by a rewards manager.         It allows to retrieve the generated rewards by a custodian contract and distribute them to staked positions.         The rewards are collected at each user action, see {IPoolCustodian} for more details about rewards collection in Pool Custodian contract.         A liquidity ratio is initialized at one and is used to compute the adjusted amount of a staked position.         It represents how much rewards one unit of adjusted amount is entitled to.         It is updated at each rewards collection based on the newly generated rewards and the total adjusted amount of staked positions.         The adjusted amount of a position is defined at staking time based on current liquidity ratio and position value.         Rewards of a staked position are computed based on the staked position adjusted amount and the current liquidity ratio.         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.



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



## Events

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
event PositionStaked(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue, uint256 adjustedAmount)
```

Emitted when a position has been staked



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| rate  | uint256 | Rate of the position in pool token decimals |
| positionValue  | uint256 | Value of the position at staking time in pool token decimals |
| adjustedAmount  | uint256 | Value of the computed adjusted amount in pool token decimals |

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
| positionRewards  | uint256 | Value of the position rewards in pool token decimals |

### RewardsClaimed

```solidity
event RewardsClaimed(uint256 indexed positionId, address indexed owner, uint256 positionRewards, uint256 adjustedAmountDecrease)
```

Emitted when rewards of a staked position has been claimed



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| positionRewards  | uint256 | Value of the position rewards in pool token decimals |
| adjustedAmountDecrease  | uint256 | Value of the computed decrease in adjusted amount in pool token decimals |

### RewardsCollected

```solidity
event RewardsCollected(uint256 rewards, uint256 liquidityRatio, uint256 unallocatedRewards)
```

Emitted when rewards are colleted



#### Parameters

| Name | Type | Description |
|---|---|---|
| rewards  | uint256 | Total amount of collected rewards in pool token decimals |
| liquidityRatio  | uint256 | Value of the computed liquidity ratio in RAY |
| unallocatedRewards  | uint256 | Amount of unallocated rewards in pool token decimals |



## Errors

### ALREADY_DISABLED

```solidity
error ALREADY_DISABLED()
```

Thrown when the module is already disabled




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


