# IProductFactory

*Atlendis Labs*

> IProductFactory

Interface of the factory contract in charge of deploying instance of one dedicated product         One Product Factory is deployed per product         Used by the Factory Router contract in order to deploy instances of any products



## Methods

### deploy

```solidity
function deploy(bytes custodianConfig, bytes feesControllerConfig, bytes parametersConfigFirstPart, bytes parametersConfigSecondPart, string name, string symbol) external nonpayable returns (address instance)
```

Deploy an instance of the product



#### Parameters

| Name | Type | Description |
|---|---|---|
| custodianConfig | bytes | Custodian-specific configurations, encoded as bytes |
| feesControllerConfig | bytes | FeesController-specific configurations, encoded as bytes |
| parametersConfigFirstPart | bytes | First batch of parameters-specific configurations specific, encoded as bytes |
| parametersConfigSecondPart | bytes | Second batch of parameters-specific configurations specific, encoded as bytes |
| name | string | Name of the ERC721 token associated to the product instance |
| symbol | string | Symbol of the ERC721 token associated to the product instance |

#### Returns

| Name | Type | Description |
|---|---|---|
| instance | address | The address of the deployed product instance |




## Errors

### INVALID_PRODUCT_PARAMS

```solidity
error INVALID_PRODUCT_PARAMS()
```

Thrown when constructor data is invalid




### UNAUTHORIZED

```solidity
error UNAUTHORIZED()
```

Thrown when sender is not authorized




### ZERO_ADDRESS_NOT_ALLOWED

```solidity
error ZERO_ADDRESS_NOT_ALLOWED()
```

Thrown when a zero address is set as input





