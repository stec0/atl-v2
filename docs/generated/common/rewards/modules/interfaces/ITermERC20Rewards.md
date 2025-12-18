# ITermERC20Rewards

*Atlendis Labs*

> ILiquidERC20Rewards

Interface of the Term ERC20 Rewards module contract         This module is controlled by a rewards manager.         The available rewards are ERC20 tokens. The available rewards to be distributed must be sent to the contract before any staking.         Amount of rewards of a staked position are computed and allocated at staking time according to various parameters:         - the value of the position,         - the locking duration,         - the distribution rate, controlled by governance,         - a multiplier computed from the locking duration.         The multiplier is a value between two bounds, the base multiplier and the max multiplier, controlled by governance.         The multiplier is obtained as the base multiplier when the locking duration is the minimum locking duration.         The multiplier is obtained as the max multiplier when the locking duration is the maximum locking duration.         Due to the nature of a rewards module, the methods {stake}, {unstake} and {claimRewards} are only callable by the rewards manager and can be called whether or not the position is staked.         These methods are meant to be idempotent and should not revert if the position is already staked or unstaked.         The governance can update the distribution rate at any time.         The governance can update the multiplier bounds at any time.         The governance can empty the contract balance that is not allocated to staked positions at any time.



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

### estimateRewards

```solidity
function estimateRewards(uint256 positionId, address owner, uint256 rate, uint256 positionValue, uint256 lockingDuration) external view returns (uint256 positionRewards)
```

Estimate the rewards associated to a position for a locking duration



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the staked position |
| owner | address | Owner of the staked position |
| rate | uint256 | Rate of the underlying position in pool token decimals |
| positionValue | uint256 | Value of the underlying position in pool token decimals |
| lockingDuration | uint256 | Duration of the locking in seconds |

#### Returns

| Name | Type | Description |
|---|---|---|
| positionRewards | uint256 | Rewards associated to the position and the locking duration if staked, in rewards token decimals |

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

### getTerm

```solidity
function getTerm(uint256 positionId) external view returns (uint256 term)
```

Retrieve the term at which the reward is unlocked



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the staked position |

#### Returns

| Name | Type | Description |
|---|---|---|
| term | uint256 | The term at which the reward is unlocked, in unix seconds |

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
function stake(uint256 positionId, address owner, uint256 rate, uint256 positionValue, uint256 lockingDuration) external nonpayable
```

Stake or the update a stake of a position at the module level         Apart from the emitted event, the method is idempotent         Only the Rewards Manager is able to trigger this method



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId | uint256 | ID of the staked position |
| owner | address | Owner of the staked position |
| rate | uint256 | Rate of the underlying position in pool token decimals |
| positionValue | uint256 | Value of the underlying position in pool token decimals |
| lockingDuration | uint256 | Duration of the locking in seconds Emits a {PositionStaked} or {LockRenewed} event. The params of the event varies according to the module type and is therefore not specified here but in the actual implementation&#39;s interface. |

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

### updateDistributionRate

```solidity
function updateDistributionRate(uint256 distributionRate) external nonpayable
```

Update the distribution rate



#### Parameters

| Name | Type | Description |
|---|---|---|
| distributionRate | uint256 | Value of the new distribution rate in rewards token decimals Emits a {DistributionRateUpdated} event |

### updateMultipliers

```solidity
function updateMultipliers(uint256 baseMultiplier, uint256 maxMultiplier) external nonpayable
```

Update the multipliers



#### Parameters

| Name | Type | Description |
|---|---|---|
| baseMultiplier | uint256 | Value of the new base multiplier in RAY |
| maxMultiplier | uint256 | Value of the new max multiplier in RAY Emits a {MultipliersUpdated} event |



## Events

### DistributionRateUpdated

```solidity
event DistributionRateUpdated(uint256 distributionRate)
```

Emitted when the distribution rate has been updated



#### Parameters

| Name | Type | Description |
|---|---|---|
| distributionRate  | uint256 | Value of the new distribution rate in rewards token decimals |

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

### LockRenewed

```solidity
event LockRenewed(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue, uint256 lockingDuration, uint256 positionRewards)
```

Emitted when a lock has been renewed



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| rate  | uint256 | Rate of the position at staking time in pool token decimals |
| positionValue  | uint256 | Value of the position at staking time in pool token decimals |
| lockingDuration  | uint256 | Duration of locking in order to unlock rewards in seconds |
| positionRewards  | uint256 | Value of the position rewards if the lock is held in rewards token decimals |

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

### MultipliersUpdated

```solidity
event MultipliersUpdated(uint256 baseMultiplier, uint256 maxMultiplier)
```

Emitted when the multipliers have been updated



#### Parameters

| Name | Type | Description |
|---|---|---|
| baseMultiplier  | uint256 | Value of the new base multiplier in RAY |
| maxMultiplier  | uint256 | Value of the new max multiplier in RAY |

### PositionStaked

```solidity
event PositionStaked(uint256 indexed positionId, address indexed owner, uint256 rate, uint256 positionValue, uint256 lockingDuration, uint256 positionRewards)
```

Emitted when a position has been staked



#### Parameters

| Name | Type | Description |
|---|---|---|
| positionId `indexed` | uint256 | ID of the position |
| owner `indexed` | address | Address of the owner of the position |
| rate  | uint256 | Rate of the position at staking time in pool token decimals |
| positionValue  | uint256 | Value of the position at staking time in pool token decimals |
| lockingDuration  | uint256 | Duration of locking in order to unlock rewards in seconds |
| positionRewards  | uint256 | Value of the position rewards if the lock is held in rewards token decimals |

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



## Errors

### ALREADY_DISABLED

```solidity
error ALREADY_DISABLED()
```

Thrown when the module is already disabled




### INVALID_BASE_MULTIPLIER_TOO_LOW

```solidity
error INVALID_BASE_MULTIPLIER_TOO_LOW(uint256 actualValue, uint256 minimumValue)
```

Thrown when the base multiplier value is too low



#### Parameters

| Name | Type | Description |
|---|---|---|
| actualValue | uint256 | Given value for the base multiplier |
| minimumValue | uint256 | Minimum value for the base multiplier in RAY |

### INVALID_TOO_LOW_MAX_MULTIPLIER

```solidity
error INVALID_TOO_LOW_MAX_MULTIPLIER(uint256 baseMultiplier, uint256 receivedValue)
```

Thrown when the max multiplier parameter is too low with respect to the base multiplier



#### Parameters

| Name | Type | Description |
|---|---|---|
| baseMultiplier | uint256 | Value of the base multiplier in RAY |
| receivedValue | uint256 | Received value for the max multiplier |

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


