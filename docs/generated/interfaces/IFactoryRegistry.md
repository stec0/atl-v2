# IFactoryRegistry

*Atlendis Labs*

> IFactoryRegistry

Interface of the Factory Registry, its responsibilities are twofold           - manage the product factories,           - use the product factories in order to deploy product instance and register them



## Methods

### deployProductInstance

```solidity
function deployProductInstance(bytes32 productId, string instanceId, bytes custodianConfig, bytes feesControllerConfig, bytes parametersConfigFirstPart, bytes parametersConfigSecondPart, string name, string symbol) external nonpayable
```

Deploy a new instance of a product and register the address using an ID



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId | bytes32 | The  ID of the registered product |
| instanceId | string | The string ID of the deployed instance of the product |
| custodianConfig | bytes | Custodian-specific configurations, encoded as bytes |
| feesControllerConfig | bytes | FeesController-specific configurations, encoded as bytes |
| parametersConfigFirstPart | bytes | First batch of parameters-specific configurations specific, encoded as bytes |
| parametersConfigSecondPart | bytes | Second batch of parameters-specific configurations specific, encoded as bytes |
| name | string | Name of the ERC721 token associated to the product instance |
| symbol | string | Symbol of the ERC721 token associated to the product instance Emits a {ProductInstanceDeployed} event |

### registerProductFactory

```solidity
function registerProductFactory(bytes32 productId, contract IProductFactory factory) external nonpayable
```

Register a new product factory



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId | bytes32 | The ID of the new product |
| factory | contract IProductFactory | The address of the factory of the new product Emits a {ProductFactoryRegistered} event |

### unregisterProductFactory

```solidity
function unregisterProductFactory(bytes32 productId) external nonpayable
```

Unregister an existing product factory



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId | bytes32 | The ID of the product Emits a {ProductFactoryUnregistered} event |



## Events

### ProductFactoryRegistered

```solidity
event ProductFactoryRegistered(bytes32 indexed productId, address factory)
```

Emitted when a new product factory has been registered



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId `indexed` | bytes32 | The ID of the new product |
| factory  | address | The address of the factory of the new product |

### ProductFactoryUnregistered

```solidity
event ProductFactoryUnregistered(bytes32 indexed productId)
```

Emitted when a product factory has been unregistered



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId `indexed` | bytes32 | The ID of the new product |

### ProductInstanceDeployed

```solidity
event ProductInstanceDeployed(bytes32 indexed productId, address indexed governance, string instanceId, address instance, bytes custodianConfig, bytes feesControllerConfig, bytes parametersConfigFirstPart, bytes parametersConfigSecondPart, string name, string symbol)
```

Emitted when a new instance of a product has been deployed



#### Parameters

| Name | Type | Description |
|---|---|---|
| productId `indexed` | bytes32 | The ID of the registered product |
| governance `indexed` | address | Address of the governance of the product instance |
| instanceId  | string | The string ID of the deployed instance of the product |
| instance  | address | Address of the deployed instance |
| custodianConfig  | bytes | Custodian-specific configurations, encoded as bytes |
| feesControllerConfig  | bytes | undefined |
| parametersConfigFirstPart  | bytes | First batch of parameters-specific configurations specific, encoded as bytes |
| parametersConfigSecondPart  | bytes | Second batch of parameters-specific configurations specific, encoded as bytes |
| name  | string | Name of the ERC721 token associated to the product instance |
| symbol  | string | Symbol of the ERC721 token associated to the product instance |



## Errors

### INVALID_PRODUCT_FACTORY_CANDIDATE

```solidity
error INVALID_PRODUCT_FACTORY_CANDIDATE()
```

Thrown when the candidate product factory does not implement the required interface




### PRODUCT_FACTORY_ALREADY_EXISTING

```solidity
error PRODUCT_FACTORY_ALREADY_EXISTING()
```

Thrown when the product factory already exists




### PRODUCT_FACTORY_NOT_FOUND

```solidity
error PRODUCT_FACTORY_NOT_FOUND()
```

Thrown when the product factory has not been found




### PRODUCT_INSTANCE_ALREADY_EXISTING

```solidity
error PRODUCT_INSTANCE_ALREADY_EXISTING()
```

Thrown when the product instance already exists





