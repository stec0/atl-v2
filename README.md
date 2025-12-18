# Atlendis Smart Contracts - V2

This repository contains the smart contract implementations, tests and deployment scripts for the second version of the Atlendis protocol.

<br />

## Protocol

Atlendis is a decentralized non custodial lending protocol that allows investors to lend assets to authorised counterparties.

As opposed to lending protocols like Aave or Compound which require the borrower to deposit collateral, Atlendis enables selected borrowers to take loans without posting any collateral. The unsecured nature of the loan exposes the lender to credit risk which is rewarded by a yield determined by the market's demand/supply dynamics.

From the borrower's perspective unsecured borrowing allows for greater capital efficiency as well as greater flexibility to optimise its capital structure.

The protocol is composed of a set of fully autonomous smart contracts that reside on the Polygon network.

The protocol offers four different variations of products that are built around the same principles. They are the following:

- Bullet Loan: this product handles a single loan, that can be fully repaid - principal and interests - at the end of the maturity.
- Bullet Coupon Loan: this product handles a single loan, for which only the principal is repaid at the end. Interest is repaid in several regular payments between the loan start and its maturity.
- Installment Loan: this product handles a single loan, for which principal and interest are repaid in several regular payments. No repayment is then due at the loan maturity.
- Revolving Credit Line: this product is designed to handle several successive loans, that can be taken against the same order book. Principal and interests are repaid at the end of the loan maturity.

<br />

## Features - Loans products

### Lenders

- <b>Deposit</b>: lenders can deposit any amount of token over the minimum deposit amount, at a rate of their choice within the rate bounds of the pool. Depending on the rate they choose, their position will either be matched by the borrower or not during a loan. Lenders can deposit during an active loan and get matched by a further borrow.
- <b>Update Rate</b>: lenders can change the rate of their positions in order to modify how much interest they are willing to get for their funds. Changing a position rate influences the chance for a position to get matched during a loan. The lower the rate, the lower the interests, but greater the chances to get matched.
- <b>Withdraw</b>: lenders can withdraw their full position if it's not matched by the borrower after the loan started. They can withdraw only the unborrowed part of their position if it was only partially matched as well. Lenders can also withdraw the payments that are done periodically to their position by the borrower in case of coupon or installment loan. Finally, lenders can withdraw the escrowed cancellation fee that is taken from the borrower if a loan is wrongfully not started.

<br />

### Borrowers

- <b>Enable book building phase</b>: borrowers can allow lenders to deposit on their pool by setting some funds aside as an escrow, in case they decide to finally not go forward with the loan. If deposits are lower than the minimum target amount, then the borrower will not lose its escrow if the loan is cancelled. If deposits are higher, then the borrower can lose up to the total amount of the escrow in case of cancellation.
- <b>Borrow</b>: borrowers can borrow funds from the order book, by matching positions from the successive rate ticks, from lower rate to higher rate. The exact rate of the loan will be decided by the state of the order book. If deposits are lower than the minimum target amount, then the borrower has to borrow the whole deposits. If deposits are higher than the minimum, the borrower can choose the loan amount up to the target amount.
- <b>Repay</b>: borrowers can repay the principal - with or without interest depending on the Loan variation - of their loan.
- <b>Make payment</b>: borrowers can make payments towards the borrowed positions. Depending on the Loan variation, these payments can be non existent, include interest only, or interest and principal. A set number of payments will have to be done during the loan lifecycle, at defined time intervals. If a borrower misses a repayment, then it can make several payments at once on the follow up payment action.

<br />

## Features - Revolving Credit Lines

### Lenders

- <b>Deposit</b>: lenders can deposit any amount of token over the minimum deposit amount, at a rate of their choice within the rate bounds of the pool. Depending on the rate they choose, their position will either be matched by the borrower or not during a loan. Lenders can deposit during an active loan and get matched by a further borrow.
- <b>Update Rate</b>: lenders can change the rate of their positions in order to modify how much interest they are willing to get for their funds. Changing a position rate influences the chance for a position to get matched during a loan. The lower the rate, the lower the interests, but greater the chances to get matched.
- <b>Withdraw</b>: lenders can withdraw part or all of their position when it is not borrowed. They will receive the principal amount they deposited as well as the interests they accrued. Full withdrawals burn the user position. Note that interests natively compound within the protocol.
- <b>Opt out</b>: if their position is matched and the lender wants to signal their intention to not be part of the next loan cycle, they can opt the position out. In that case, the position will stop being available for borrowing at the end of the current loan cycle. At that point, the user can withdraw its funds at any time. See the [associated schema](docs/schemas/data-structures/opt-out.png) for more precision.
- <b>Detach</b>: if their position is partially matched, a lender can detach it, which means withdrawing its unborrowed part. The position will then be fully borrowed. See the [associated schema](docs/schemas/data-structures/detach.png) for more precision.
- <b>Exit</b>: if a position is matched and lenders wish to exit the loan, they can choose to swap the debt within their position with other lenders who have positions within the order book. Exits can be partial or full, full exits burn the position. Partial exits are only possible for fully borrowed positions. Users will then get back the unborrowed part of their position, the interests they accrued during the loan, and the amount that was borrowed. Note that the borrowed amount that is given back to the user can vary depending on the situation of the order book. The exit function optimises the amount so that the amount paid back at the end of the loan remains the same, which can change the amount to be borrowed to achieve the same result. For example, it is necessary to borrow less funds at 10% to achieve the same end of loan value as it is for a 5% rate. Depending on the position they matched, users will get the corresponding borrowed amount. Note also that interests accrued being advanced by other users positions, the exiting user will also pay for the potential interests generated by these advanced interests. See the [associated schema](docs/schemas/data-structures/exit.png) for more precision.
- <b>Prepare</b>: lenders that have been matched can choose to prepare their position for the next loan cycle, and effectively send part of their position to another rate tick. This action will end up creating a new position that is awaiting the current loan end to become active. The remainder of the old position is being opted out. Note that the remainder position cannot be less than the minimum deposit amount. Prepared positions cannot be used in any way before the end of the current loan. After that they become like any other position, a part of the regular order book.

Note that when the loan is near repayment, governance can activate a freeze period, which prevents lenders from withdrawing any funds from the pool, as well as opting out their positions. This is to let the borrower enough time to organize the fiat on ramp to satisfy loan repayment, as well as to plan the next loan depending on the liquidity available in the pool. The freeze period is a parameter of the pool, can be disabled by governance if not applicable to the pool, and will typically not exceed 1 to 3 open days.

<br />

### Borrowers

- <b>Borrow</b>: borrowers can borrow funds from the order book, by matching positions from the successive rate ticks, from lower rate to higher rate. The exact rate of the loan will be decided by the state of the order book. If the maximum borrowable amount for a pool is not reached and there are funds available, a borrower can further borrow to get more funds. The amount to be repaid accrues accordingly to borrowings times. See the [cases schema](docs/schemas/data-structures/borrow-cases.png) and [further borrow schema](docs/schemas/data-structures/further-borrowing-compounding.png) for more precision.
- <b>Repay</b>: borrowers can repay their loan, to be able to start a new loan cycle. If the loan is repaid after maturity, then it enters a late repayment stage, which will trigger additional fees. As of v2.1, some loans can be early repaid, which means that the loans can be repaid before the start of the repayment period to reduce to total interests paid by borrowers. The activation of the early repayment feature is controlled by governance, which can choose to disable it. See the [associated schema](docs/schemas/data-structures/early-repay.png) for more precision.
- <b>Rollover</b>: borrowers can rollover their loans, starting a new loan cycle in the same transaction as the repayment of the last cycle. The rollover feature is controlled by governance that can choose to disable it, in order for borrowers to not be able to rollover their loans indefinitely. Borrowers have several options when considering a rollover, which are the following : - rollover the same borrowed amount as the previous cycle, which will require them to repay interests and fees during the transaction - rollover the borrowed amount plus interests and fees, in order to not have to send any token at rollover time - borrow more during the new cycle, which will result in a net sending of token to the borrower - borrow less during the new cycle, which will result in a net sending of token by the borrower
  See the [associated schema](docs/schemas/data-structures/rollover-without-fees.png) for more precision.

<br />

## Features - Products periphery

See the [product overview schema](docs/schemas/product-overview.png) for a visible representation of the pool and the below periphery contracts.

### Funds custody

Each pool has a dedicated contract that handles funds custody. The funds can be either staying in this contract or be deposited in a third party yield provider like Aave or Compound. Governance can change the underlying yield provider if new opportunities emerge. Only the pool contract has the right to deposit and withdraw from the custodian contract.

Note that the yield provider switch is set behind a timelock to allow lenders to get out of the pool before its execution if they are not comfortable with the new setting.

See the [associated schema](docs/schemas/pool-custodian-overview.png) for a visible reprensentation of the pool custodian contract.

<br />

### Fees controller

Each pool has a contract dedicated to fees management. For now, fees are flat and taken during specific actions, like withdrawing (management fee), borrowing (borrowing fee) and repayment (interest fee). The fee controller decides how much fee is taken, and the fees are directly sent to it. Governance can then withdraw the fees from the controller.

Governance has the possibility to deploy new implementations of the fees controller to allow for more complex fee management, which might or migh not include taking token fees from the pool directly.

See the [associated schema](docs/schemas/fees-controller-overview.png) for a visible representation of the fees controller contract.

<br />

### Roles manager

Each pool has a dedicated contract to roles management. Roles are:

- Lender: for permissioned pools, lender have to be authorised to perform actions in the pool.
- Borrower: all borrower addresses have to be authorised to take loans.
- Repayer: all repayer addresses have to be authorised to repay loans.
- Operator: by default, positions are not transferable, except when the transfer is initiated by an operator.

Governance has the possibility to deploy new implementations of the roles manager to allow for different permissioning policies. For example, lenders could be authorised to perform actions in the pool depending on the state of a third party contract, instead of having to be authorised manually.

See the [associated schema](docs/schemas/roles-manager-overview.png) for a visible representation of the roles manager contract.

<br />

### Position rewards

A rewards program can be setup for a pool in order to let users stake their positions and earn various rewards.

The rewards manager is the contract where users will perform all the actions related to staking:

- staking a position,
- unstaking a position,
- claim the rewards of a staked position,
- update the stake,
- manage the underlying staked position.

The rewards are generated and distributed by rewards module contracts registered in the rewards manager. Each rewards module implements its ways of collecting and distributing the rewards to the staked positions but two types of rewards module are considered:

- Continuous rewards module: the rewards are collected and distributed to the staked positions at every action,
- Terms rewards module: the rewards are computed and allocated at staking time for a chosen duration, after which they are redeemable. If the user unstakes its position, it renounces to its promised rewards.

See the [associated schema](docs/schemas/rewards-program-overview.png) for a visible representation of the rewards contracts.

#### Rewards module implementations

The existing implementations for continuous rewards modules are:

- Custodian rewards: the rewards accrued by the idle funds in the pool are sent back as rewards for the staked positions,
- ERC20 token rewards: tokens are transferred to the module in order to be distributed back to the staked positions. The module distributes a fixed amount of tokens per second, the amount received by each position depends on the total amount of positions staked.

The existing implementations for term rewards modules are:

- ERC20 token: tokens are transferred to the module in order to be distributed back to the staked positions. When a user stakes its position, the reward is computed based on the position amount, the chosen locking duration and internal parameters of the module. The reward is redeemable after the locking duration.
- ERC20 token with rate weight: it is an extension of the above module but rewards computation takes also into account the rate of the position.

  <br />

### Non standard cases mitigation

If the pool has entered a state that is not within the bounds of the pool contract, the follow up operations are done by a specific contract handling the non standard case. Such cases can be either a default - the borrower did not repay its loan, and all operations in the pool have to be stopped - or an issue was found in the code of the pool contract that cannot be solved with the pool remaining in function.

In these cases, governance can put the pool in `NON_STANDARD` status, which stops all operations. Remaining unborrowed funds are sent to a mitigation module contract deployed for the occasion.
Users can then send their position there in exchange for a compensation, which calculation depends on the case. The compensation distribution calculation is done off chain, and then published to the mitigation module. Withdrawn positions are then burnt, and if the value gotten back by the user is less that the current value of the burned position, then a debt nft is minted.

This debt nft has no intrinsic use at this time, but will represent the share of the user in the pool in follow up actions.

Note that for both Loans and Revolving Credit Lines products, the non stardard case handling procedure sits behind a timelock, to make sure that lenders can perform the actions they want before the procedure is actually started.

<br />

### Pool Migration

There are several cases in which a new pool can be deployed for a borrower, some of them are:

- a new version of the pool contract was developped, and a new pool has to be deployed to take advantage of the new features
- the parameters of the pool do not fit the borrower's use case anymore, and have to be readjusted

In order to ease the transition between the pools, a migration contract can be used to bundle all the necessary actions in a single transaction. By using this helper contract, the lenders will be able to easily withdraw their position and deposit it in the new pool in an atomic manner.

Such migration contracts exist for v1 -> v2 migrations, as well as v2 -> v2 migrations. See the [associated schema](docs/schemas/migration-contract-flow.png) for more information.

<br />

## Note on governance

The Atlendis protocol being a technology layer to facilitate uncollateralized lending, it relies heavily on governance to organize the lifecycle of the pool. In that regard, governance has important privileges in the protocol, and constitutes a point of failure. For these reasons, what the governance address can and can't do should be understood by users.

Governance actions can be separated into four categories:

- Maintain protocol : deploy new products factories, upgrade contracts etc
- Pool day to day operations : deploy pools, allow and disallow users addresses (borrowers, lenders, fees operator)
- Manage Pool parameters : change pool parameters (for example update maximum borrowable amount, update minimum deposit amount, change yield provider)
- Handle Pools non standard resolution paths : start and execute non standard repayment procedure (early repay, partial repay, default), and start and execute rescue procedure

Note that the two non standard resolution paths are the only instances in which governance might have access to users funds, mainly to recover them in case of unforeseen issues.
For that reason, these operations are behind timelocks, which means that there will have to be a fixed amount of time between the starting of the procedures and their execution, leaving the time for users that don't agree with the procedures to manage their positions accordingly.

For all the reasons described above, governance addresses management is very sensitive and will be handled with great attention by the Atlendis Labs team. In particular, the governance address will consist in a Safe multisignature contract, managed by the team. The team will follow best practices to reduce the attack surface as much as possible.

<br />

## Repository

The repository is structured as follows :

```
...
├── src                                   <- Solidity contracts
│   ├── common                            <- Common parts of all pools
│   ├── FactoryRegistry.sol               <- Governance layer over products
│   └── products                          <- Products of the Atlendis Protocol V2
├── scripts                               <- Deployment and usability scripts
├── test                                  <- Smart contract tests
│   ├── unit                              <- Unit tests - Forge tests
│   ├── operational                       <- Operational tests - Mocha tests
│   └── functional                        <- Functional tests - Forge tests
├── foundry.toml                          <- Foundry configurations
├── hardhat.config.ts                     <- Hardhat configurations
...
```

</br>

## Smart contracts

### Quantities and units

The durations are expressed in seconds.

The amounts are expressed in token precision, i.e. according to the decimals of the contextual associated ERC20.

Rate quantities are annualized and are expressed in token precision per year.

The yieldProvider, an index that keeps track of accumulated interest is expressed in RAY.

</br>

### Arithmetics precision

The protocol relies heavily on on-chain calculations to compute position values, loans amounts and accruals. This kind of calculations notably involves precision issues in calculations, because of how integer devisions in Solidity are truncated. These imprecisions can especially risk underflows, when substracting two quantities (for example when withdrawing a position).

For these reasons, all calculations results in the Atlendis protocol are carefully rounded up or down depending on the context to reduce the possibilities of underflows. Globally, calculations are skewed towards leaving dust to accumulate in the protocol. All actions that results in protocol quantities increasing, like deposits, are rounded up, while all actions resulting in protocol quantities decreasing, like withdrawals, are rounded down.

The amount of dust that will accumulate will be extremely limited, these measures being taken to protect users against unexpected reverts rather that reducing their returns.

</br>

### External libraries

#### FixedPointMathLib @solmate

The `FixedPointMathLib` library of [Solmate](https://github.com/transmissions11/solmate) is used in order to perform multiplications and divisions according to a fixed denominator.

The code uses an overlay library of the so called `mulDivDown` internal function exposed by the Solmate library in order to allow for multiplication and division.

The overlay library imposes that all multiplications and divisions results are rounded down.

</br>

### Token integrations

The Atlendis protocol organizes lending of underlying tokens, and thus relies on these tokens implementations to properly function. In particular, the nature of the protocol's internal accounting operations is not compatible with tokens with certain features, such as fees on transfers or rebasing. Any manipulation modifying the balance of the holder will break the protocols invariant, resulting in impredictible behaviour.

It is for that reason that the Atlendis Labs team will conduct an audit of the tokens it opens pools with, in order to evaluate potential issues like the one described above. In particular, at launch pools are expected to mainly use USDC, which is strictly compatible with the protocol, as opposed to USDT for example, which has a fee on transfer mechanism that could break the protocol if activated.

<br />

## Development

### Environment variables

Most of the scripts require environment variables to be filled in a `.env` file.

One can find an example of the needed environment variables in the file `.env.example`.

### Installation

This repository uses Hardhat for deployment and Foundry for testing. Compilation can be achieved using both. It is advised to the developer to follow the installation instructions for both.

#### Foundry dependencies

Download Foundry

```bash
curl -L https://foundry.paradigm.xyz | bash
```

Install Foundry

```bash
foundryup
```

Install contracts dependency

```bash
forge install
```

#### JavaScript dependencies

Use configured node and npm versions using [nvm](https://github.com/nvm-sh/nvm)

```bash
nvm use
```

Install JavaScript dependencies

```bash
yarn install
```

### Compile

Compile the contracts in the `src` directory

```bash
make build-local
```

Or alternatively using Hardhat

```bash
npx hardhat compile
```

### Running Slither

This project uses [Slither](https://github.com/crytic/slither) in order to perform static analysis of the codebase for vulnerabilities.

One will need to install Slither locally using the [installation instructions](https://github.com/crytic/slither#how-to-install) in order to run the analysis.

```bash
pip3 install slither-analyzer
```

The docker version is not recommended for now.

Run the analysis using

```bash
slither .
```

The configurations for Slither can be found in the `slither.config.json` file.

</br>

## Deploy, Upgrade & Usability Scripts

This projects leverages hardhat and the OpenZeppelin upgrades plugin to deploy and upgrade contracts.

Upgradability is implemented using the UUPS pattern (More information: [here](https://github.com/FredCoen/Proxy_implementations_with_forge#uups-proxy))

For upgradeable contracts this project leverages the `openzeppelin-upgrades` Hardhat plugin. This project only has the FactoryRegistry contract as upgradable.

Output of the `upgrades` plugin operations will be written under the `.openzeppelin/` folder.

Output of the other deployments will be written under the `deployments/` folder.

It is not advised to modify by hands the generated files located in those folders, scripts are supposed to automatically handled them.

### Versionning

- 06/23 - v2.0 : first version of production ready Revolving Credit Lines
- 09/23 - v2.1 : second version of production ready Revolving Credit Lines, includes early repayment and loan rollover

### Running scripts

In order to run the scripts, please begin by setting up your environment variables and install the JavaScript dependencies.

Contract artifacts must be genetated before using the scripts

```console
yarn cli:prepare
```

The scripts are managed by a global CLI managing smaller CLIs, each CLI having its own set of scripts and descriptions

```console
yarn cli -h
```

When running a script, every network configured in `hardhat.config.ts` can be used.

```console
# shortcut for Polygon Amoy
yarn cli:amoy -h

# shortcut for Polygon
yarn cli:polygon -h

# general case
HARDHAT_NETWORK=<name of the network> yarn cli -h
```

In every script, the `deployer` account, setup in `hardhat.config.ts` is used in order to deploy new contracts.

**When governance action is needed, the scripts will by default print the transaction data associated to the action. When in development, governance signer is available and transactions may be directly signed and broadcasted using the `--dev` option.**

Each script has its own set of options and description, they can be shown using the help option.

```console
yarn cli factory deploy-registry -h
yarn cli adapters deploy -h
```

#### Note on contracts deployment frontrunning

Currently, the deployment of the FactoryRegistry contract is not protected against frontrunning, meaning that an external actor could in theory call the initialize function before the deployer, right after the contract was deployed.
The Atlendis Labs team is aware of this, and will check that the contracts are initialized as expected before releasing any address publicly.

### Script domain

The scripts are dispatched according to their domain.

Each domain has its own smaller CLI where informations are available. A domain will handle deployment, upgrade, governance scripts and development scripts for contracts related to it.

```console
# Handle things related to Factory Registry and factories
yarn cli factory -h
# Handle things related to Custodian Adapters
yarn cli adapters -h
# Handle things related to Bullet Loan
yarn cli bl -h
# Handle things related to Revolving Credit Line
yarn cli rcl -h
# Handle things related to Rewards
yarn cli rewards -h
```

### Verification

Contracts that are deployed by the `deployer` during the scripts are automatically verified.

Contracts deployed through factories are only verified in `dev` mode, i.e. when deployment is immediate. In production, the deployment of a new product instance will be done through a multisig transaction. In this case, once the deployment has been done, it is possible to verify the deployed contracts using the `confirmation` scripts such as `yarn cli rcl confirm -h` or `yarn cli sbi confirm -h`.

## Tests

### Run functional tests

```bash
make functional-tests <NETWORK> <TOKEN>
```

Run individual functional test:

```bash
make single-functional-test <NETWORK> <TOKEN> TEST_NAME=<fileName>
```

Available tokens are `DAI` and `USDC`, available networks are `MAINNET` and `MATIC`.

### Run unit tests

**Note:** To run loan unit tests against non default pool duration configurations populate the appropriate values in the `.env` file as demonstated in `.env.example`.

```bash
make unit-tests
```

Run individual unit test:

```bash
make single-unit-test TEST_NAME=<testName>
```

The `TOKEN_DECIMALS` environment variable can be used to set the number of decimals the unit tests are ran against. Default is 18, usual options are 6 - like USDC and USDT - and 18 - like most tokens, DAI for example.

```bash
TOKEN_DECIMALS=6 make unit-tests
```

### Run invariant tests

Invariant testing allows for a set of invariant expressions to be tested against randomized sequences of pre-defined function calls from pre-defined contracts. After each function call is performed, all defined invariants are asserted. The main advantage in using invariant tests rather than unit/integration tests with the same test assertions, is in order to traverse different call-chain possibilties within the contract(s) without explicitly defining them all.

Run invariants tests:

```bash
make invariants-tests
```

### Run operational tests

```bash
npx hardhat test
```

</br>

### Coverage

To display current coverage run:

```bash
forge coverage --report summary
```

Tip:
When working on coverage run ``forge coverage --report lcov` to generate a lcov report. If in VS Code install the following [extension](https://marketplace.visualstudio.com/items?itemName=ryanluker.vscode-coverage-gutters) to have the none covered code highlighted in the gutter.

## Documentation

Documentation is generated using [dodoc Hardhat plugin](https://github.com/primitivefinance/primitive-dodoc/pkgs/npm/hardhat-dodoc)

```bash
yarn doc:generate
```
