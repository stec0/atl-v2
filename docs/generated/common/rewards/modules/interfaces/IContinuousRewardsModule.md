# IContinuousRewardsModule

*Atlendis Labs*

> IContinuousRewardsModule

Interface of a Continuous Rewards module contract         A module implementing this interface is meant to be controlled by a rewards manager.         It allows to retrieve rewards and continuously distribute them to staked positions.         The ways to retrieve and distribute the rewards are specifics for each module type.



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


