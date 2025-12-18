import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { checkSigner, confirm, confirmDeployer, getHardhatNetworkName, retrieveLatestFactoryRegistry } from '.'
import {
  ERC20,
  FactoryRegistry,
  PoolCustodian,
  RevolvingCreditLine,
  Bullet,
  StandardRolesManager,
  Loan,
  CouponBullet,
  InstallmentLoan,
  PoolTokenFeesController,
  FactoryRegistryFactory,
  BulletFactory,
  CouponBulletFactory,
  InstallmentLoanFactory,
  RevolvingCreditLineFactory,
  PoolCustodianFactory,
  StandardRolesManagerFactory,
  PoolTokenFeesControllerFactory,
  ERC20Factory,
} from '../../releases-typings'
import { ethers } from 'ethers'

type InstanceContract = {
  loan: Loan
  bulletLoan: Bullet
  couponBulletLoan: CouponBullet
  installmentLoan: InstallmentLoan
  rcl: RevolvingCreditLine
}

type InstanceType = 'bulletLoan' | 'couponBulletLoan' | 'installmentLoan' | 'rcl' | 'loan'

export type ActionPayload<TInstanceType extends InstanceType> = {
  network: ethers.Network
  deployer: string
  factoryRegistry: FactoryRegistry
  instance: InstanceContract[TInstanceType]
  custodian: PoolCustodian
  rolesManager: StandardRolesManager
  fees: PoolTokenFeesController
  token: ERC20
  governance: string
  instanceId: string
  shouldSendTransaction: boolean
}

export type ContractName = 'pool' | 'rolesManager' | 'custodian' | 'fees'

type MappedContract<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
> = TContractName extends 'pool'
  ? InstanceContract[TInstanceType]
  : TContractName extends 'rolesManager'
    ? StandardRolesManager
    : TContractName extends 'custodian'
      ? PoolCustodian
      : TContractName extends 'fees'
        ? PoolTokenFeesController
        : never

export type Methods<TInstanceType extends InstanceType, TContractName extends ContractName> = MappedContract<
  TInstanceType,
  TContractName
> extends ethers.BaseContract
  ? Parameters<MappedContract<TInstanceType, TContractName>['interface']['getFunction']>[0]
  : never

type MethodParamers<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
  TMethod extends Methods<TInstanceType, TContractName>,
> = MappedContract<TInstanceType, TContractName> extends ethers.BaseContract
  ? // @ts-ignore Good typescript challenge to fix this, it's working but I don't know how to properly type it
    Parameters<MappedContract<TInstanceType, TContractName>[TMethod]>
  : never

export type RunOperatedInstanceScriptPayload<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
  TMethod extends Methods<TInstanceType, TContractName>,
> = {
  contract: TContractName
  method: TMethod
  args:
    | MethodParamers<TInstanceType, TContractName, TMethod>
    | ((payload: ActionPayload<TInstanceType>) => Promise<MethodParamers<TInstanceType, TContractName, TMethod>>)
}

export async function runGovernanceInstanceScript<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
  TMethod extends Methods<TInstanceType, TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  instanceType: TInstanceType,
  payload: InstanceScriptPayload,
  scriptPayload: RunOperatedInstanceScriptPayload<TInstanceType, TContractName, TMethod>,
) {
  await runOperatedInstanceScript(
    hre,
    instanceType,
    payload,
    (actionPayload) => actionPayload.governance,
    scriptPayload,
  )
}

export async function runBorrowerInstanceScript<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
  TMethod extends Methods<TInstanceType, TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  instanceType: TInstanceType,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<TInstanceType, TContractName, TMethod>,
) {
  await runOperatedInstanceScript(
    hre,
    instanceType,
    { ...payload, shouldSendTransaction: true },
    payload.borrower,
    scriptPayload,
  )
}

export async function runOperatedInstanceScript<
  TInstanceType extends InstanceType,
  TContractName extends ContractName,
  TMethod extends Methods<TInstanceType, TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  instanceType: TInstanceType,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: ActionPayload<TInstanceType>) => Promise<string> | string),
  { contract: contractName, method, args }: RunOperatedInstanceScriptPayload<TInstanceType, TContractName, TMethod>,
) {
  await runInstanceScript(hre, instanceType, payload, async (hre, actionPayload) => {
    let methodArgs: MethodParamers<TInstanceType, TContractName, TMethod>
    if (typeof args === 'function') {
      methodArgs = await args(actionPayload).catch((err) => {
        console.error(
          `\nError during args retrieval.

        Actual error: `,
          (err as any).message,
        )
        process.exit(1)
      })
    } else {
      methodArgs = args
    }

    const {
      factoryRegistry,
      governance,
      instanceId,
      instance,
      shouldSendTransaction,
      custodian,
      fees,
      token,
      rolesManager,
    } = actionPayload

    const operator = typeof operatorAddress === 'string' ? operatorAddress : await operatorAddress(actionPayload)

    const factoryRegistryAddress = await factoryRegistry.getAddress()
    const instanceAddress = await instance.getAddress()
    const custodianAddress = await custodian.getAddress()
    const rolesManagerAddress = await rolesManager.getAddress()
    const feesAddress = await fees.getAddress()
    const tokenAddress = await token.getAddress()

    const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        Governance address: ${governance} (derived from factory registry)
        Instance identifier: ${instanceId}
        ${instanceType}:
            Identifier: ${instanceId}
            Pool: ${instanceAddress}
            Custodian: ${custodianAddress}
            Roles Manager: ${rolesManagerAddress}
            Token: ${tokenAddress}
            Fees Controller: ${feesAddress}

        Operator: ${operator}

        Target contract: ${contractName}
        Method: ${method.toString()}
        Method args: ${JSON.stringify(methodArgs, null, 4)}
    `)
    if (!inputsConfirmed) {
      console.warn('\n Script aborted. Exiting. \n')
      process.exit(0)
    }

    const contract =
      contractName === 'pool'
        ? instance
        : contractName === 'custodian'
          ? custodian
          : contractName === 'rolesManager'
            ? rolesManager
            : contractName === 'fees'
              ? fees
              : undefined

    if (!contract) {
      throw new Error(`Unable to retrieve the contract for contract name ${contractName}`)
    }

    const operatorSigner = await hre.ethers.getSigner(operator)

    await (
      contract.connect(operatorSigner) as Record<
        TMethod,
        { staticCall: (...args: MethodParamers<TInstanceType, TContractName, TMethod>) => Promise<any> }
      >
    )[method]
      .staticCall(...methodArgs)
      .catch((err) => {
        console.error(
          `\n❌ The transaction will fail.
      
      Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
      
      Actual error: `,
          (err as any).message,
        )
        process.exit(1)
      })

    if (!shouldSendTransaction) {
      const populatedTransaction = await (
        contract.connect(operatorSigner) as Record<
          TMethod,
          {
            populateTransaction: (
              ...args: MethodParamers<TInstanceType, TContractName, TMethod>
            ) => Promise<ethers.ContractTransaction>
          }
        >
      )[method].populateTransaction(...methodArgs)
      console.log('\n✔️ Here is the populated transaction: ', {
        instanceId,
        factoryRegistry: factoryRegistryAddress,
        singleBondIssuance: instanceAddress,
        governance,
        operator,
        method,
        methodArgs,
        populatedTransaction,
      })
    } else {
      const signer = await checkSigner(hre, operator)
      if (!signer) {
        console.error(
          `\n❌ Unable to perform basic operation with the derived signer. Expected address is ${operator}.
            Please make sure you have configured the proper address to do this transaction.
            `,
        )
        process.exit(1)
      }
      const tx = await (
        contract.connect(signer) as Record<
          TMethod,
          (
            ...args: MethodParamers<TInstanceType, TContractName, TMethod>
          ) => Promise<ethers.ContractTransactionResponse>
        >
      )[method](...methodArgs)
      console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

      await tx.wait()
      console.log(`\n✔️ Transaction has been included in a mined block.\n`)
    }
  })
}

export type InstanceScriptPayload = {
  factoryRegistry?: string
  instanceId: string
  shouldSendTransaction: boolean
}
export async function runInstanceScript<TInstanceType extends InstanceType>(
  hre: HardhatRuntimeEnvironment,
  instanceType: TInstanceType,
  payload: InstanceScriptPayload,
  action: (hre: HardhatRuntimeEnvironment, actionPayload: ActionPayload<TInstanceType>) => Promise<void>,
) {
  const network = await hre.ethers.provider.getNetwork()
  let factoryRegistryAddress = payload.factoryRegistry
  if (!factoryRegistryAddress) {
    const latestFactoryRegistry = await retrieveLatestFactoryRegistry()
    if (!latestFactoryRegistry) {
      console.error(
        `❌ Unable to retrieve previous deployed factory on hardhat network ${getHardhatNetworkName()} with chain ID ${
          network.chainId
        }.\nPlease make sure to have deployed a factory registry.\nLearn more with \`yarn cli factory deploy-registry -h\``,
      )
      process.exit(1)
    }
    factoryRegistryAddress = latestFactoryRegistry.proxy
  }

  const { deployer } = await hre.getNamedAccounts()
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

  const factoryRegistry = FactoryRegistryFactory.connect(factoryRegistryAddress, hre.ethers.provider)

  const instanceAddress = await factoryRegistry.productInstances(payload.instanceId)
  if (instanceAddress === ethers.ZeroAddress) {
    console.error(`\n❌ Product instance with ID ${payload.instanceId} is not registered. Please, deploy it first.\n`)
    process.exit(1)
  }

  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  let instance: InstanceContract[TInstanceType]
  switch (instanceType) {
    case 'loan':
      instance = BulletFactory.connect(instanceAddress, hre.ethers.provider) as InstanceContract[TInstanceType]
      break
    case 'couponBulletLoan':
      instance = CouponBulletFactory.connect(instanceAddress, hre.ethers.provider) as InstanceContract[TInstanceType]
      break
    case 'bulletLoan':
      instance = BulletFactory.connect(instanceAddress, hre.ethers.provider) as InstanceContract[TInstanceType]
      break
    case 'installmentLoan':
      instance = InstallmentLoanFactory.connect(instanceAddress, hre.ethers.provider) as InstanceContract[TInstanceType]
      break
    case 'rcl':
      instance = RevolvingCreditLineFactory.connect(
        instanceAddress,
        hre.ethers.provider,
      ) as InstanceContract[TInstanceType]
      break
    default:
      throw new Error(`Unknown instance type, got ${instanceType}`)
  }

  const custodianAddress = await instance.CUSTODIAN()
  const custodian = PoolCustodianFactory.connect(custodianAddress, hre.ethers.provider)

  const rolesManagerAddress = await instance.getRolesManager()
  const rolesManager = StandardRolesManagerFactory.connect(rolesManagerAddress, hre.ethers.provider)

  const feesControllerAddress = await instance.FEES_CONTROLLER()
  const fees = PoolTokenFeesControllerFactory.connect(feesControllerAddress, hre.ethers.provider)

  const tokenAddress = await custodian.token()
  const token = ERC20Factory.connect(tokenAddress, hre.ethers.provider)

  const governance = await factoryRegistry.owner()

  await action(hre, {
    network,
    deployer,
    factoryRegistry,
    instance,
    custodian,
    rolesManager,
    fees,
    token,
    governance,
    shouldSendTransaction: payload.shouldSendTransaction,
    instanceId: payload.instanceId,
  })
}
