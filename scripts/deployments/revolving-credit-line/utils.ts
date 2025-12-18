import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { ethers } from 'ethers'
import * as fs from 'fs/promises'
import { JsonFragment } from '@ethersproject/abi'
import { FactoryRegistryFactory, RevolvingCreditLineFactory } from '../../releases-typings'
import {
  ensureFolderExistence,
  verifyContract,
  ActionPayload,
  ContractName,
  InstanceScriptPayload,
  Methods,
  runInstanceScript,
  runOperatedInstanceScript,
  RunOperatedInstanceScriptPayload,
  getHardhatNetworkName,
  findFactoryRelease,
  deriveFactoryDependenciesVersions,
  retrieveReleasedContractArtifact,
} from '../utils'

export type RCLActionPayload = ActionPayload<'rcl'>

export async function runGovernanceRCLScript<
  TContractName extends ContractName,
  TMethod extends Methods<'rcl', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  scriptPayload: RunOperatedInstanceScriptPayload<'rcl', TContractName, TMethod>,
) {
  await runOperatedRCLScript(hre, payload, (actionPayload) => actionPayload.governance, scriptPayload)
}

export async function runBorrowerRCLScript<
  TContractName extends ContractName,
  TMethod extends Methods<'rcl', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<'rcl', TContractName, TMethod>,
) {
  await runOperatedRCLScript(hre, { ...payload, shouldSendTransaction: true }, payload.borrower, scriptPayload)
}

async function runOperatedRCLScript<TContractName extends ContractName, TMethod extends Methods<'rcl', TContractName>>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: RCLActionPayload) => Promise<string> | string),
  scriptPayload: RunOperatedInstanceScriptPayload<'rcl', TContractName, TMethod>,
) {
  await runOperatedInstanceScript(hre, 'rcl', payload, operatorAddress, scriptPayload)
}

export function runRCLScript(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  action: (hre: HardhatRuntimeEnvironment, actionPayload: RCLActionPayload) => Promise<void>,
) {
  return runInstanceScript(hre, 'rcl', payload, action)
}

type RCLArguments = {
  governance: string
  custodianConfig: {
    tokenAddress: string
    bytes: string
  }
  feesConfig: {
    withdrawalFeesPercentage: string
    exitFeesInflectionThreshold: string
    exitFeesMinPercentage: string
    exitFeesInflectionPercentage: string
    exitFeesMaxPercentage: string
    borrowingFeesPercentage: string
    interestFeesPercentage: string
    bytes: string
  }
  parametersConfig: {
    maxBorrowableAmount: string
    minRate: string
    maxRate: string
    rateSpacing: string
    repaymentPeriodDuration: number
    loanDuration: number
    lateInterestFeesRate: string
    minDepositAmount: string
    bytes: string
  }
  name: string
  symbol: string
  token: string
}

export type PendingRevolvingCreditLine = {
  _comment: string
  status: 'pending'
  instanceId: string
  productId: string
  factoryRegistry: string
  rclFactory: string
  arguments: RCLArguments
  libraries: {
    FundsTransfer: string
    PositionHelpers: string
    BorrowerLogic: string
    LenderLogic: string
    RCLValidation: string
  }
  revolvingCreditLine: {
    abi: JsonFragment[]
  }
  custodian: {
    abi: JsonFragment[]
  }
  rolesManager: {
    abi: JsonFragment[]
  }
  feesController: {
    abi: JsonFragment[]
  }
  populatedTransaction?: ethers.ContractTransaction
  createdAt: string
}

export type ConfirmedRevolvingCreditLine = {
  _comment: string
  status: 'confirmed'
  instanceId: string
  productId: string
  factoryRegistry: string
  rclFactory: string
  arguments: RCLArguments
  libraries: {
    FundsTransfer: string
    PositionHelpers: string
    BorrowerLogic: string
    LenderLogic: string
    RCLValidation: string
  }
  revolvingCreditLine: {
    address: string
    abi: JsonFragment[]
  }
  custodian: {
    address: string
    abi: JsonFragment[]
  }
  rolesManager: {
    address: string
    abi: JsonFragment[]
  }
  feesController: {
    address: string
    abi: JsonFragment[]
  }
  populatedTransaction?: ethers.ContractTransaction
  createdAt: string
  confirmedAt: string
}

type RegisterPendingRevolvingCreditLine = {
  instanceId: string
  productId: string
  factoryRegistryAddress: string
  rclFactoryAddress: string
  arguments: RCLArguments
  populatedTransaction?: ethers.ContractTransaction
}

export async function registerPendingRevolvingCreditLine(
  hre: HardhatRuntimeEnvironment,
  name: string,
  network: ethers.Network,
  payload: RegisterPendingRevolvingCreditLine,
) {
  const factoryVersion = await findFactoryRelease(hre, payload.rclFactoryAddress)
  if (!factoryVersion) {
    throw new Error(`Release for RCLFactory ${payload.rclFactoryAddress} not found`)
  }

  const associatedContractVersions = await deriveFactoryDependenciesVersions(factoryVersion, [
    'FundsTransfer',
    'PositionHelpers',
    'BorrowerLogic',
    'LenderLogic',
    'RCLValidation',
    'RevolvingCreditLine',
    'PoolCustodian',
    'StandardRolesManager',
    'PoolTokenFeesController',
  ])
  if (!associatedContractVersions) {
    throw new Error(`Could not derive versions of related contracts for RCLFactory of version ${factoryVersion}`)
  }

  const FundsTransfer = await hre.deployments.get(`FundsTransfer_${associatedContractVersions.FundsTransfer}`)
  const PositionHelpers = await hre.deployments.get(`PositionHelpers_${associatedContractVersions.PositionHelpers}`)
  const BorrowerLogic = await hre.deployments.get(`BorrowerLogic_${associatedContractVersions.BorrowerLogic}`)
  const LenderLogic = await hre.deployments.get(`LenderLogic_${associatedContractVersions.LenderLogic}`)
  const RCLValidation = await hre.deployments.get(`RCLValidation_${associatedContractVersions.RCLValidation}`)

  const rclArtifact = await retrieveReleasedContractArtifact(
    'RevolvingCreditLine',
    associatedContractVersions.RevolvingCreditLine,
  )
  const custodianArtifact = await retrieveReleasedContractArtifact(
    'PoolCustodian',
    associatedContractVersions.PoolCustodian,
  )
  const rolesManagerArtifact = await retrieveReleasedContractArtifact(
    'StandardRolesManager',
    associatedContractVersions.StandardRolesManager,
  )
  const feesControllerArtifact = await retrieveReleasedContractArtifact(
    'PoolTokenFeesController',
    associatedContractVersions.PoolTokenFeesController,
  )

  const addendum = getHardhatNetworkName()
  const path = `deployments/${addendum}/revolving-credit-line`
  await ensureFolderExistence(path)

  const data: PendingRevolvingCreditLine = {
    _comment: `🐔 🐔 🐔 THIS FILE WAS AUTOMATICALLY GENERATED, modify at your own risk 🐔 🐔 🐔`,
    status: 'pending',
    instanceId: name,
    productId: payload.productId,
    factoryRegistry: payload.factoryRegistryAddress,
    rclFactory: payload.rclFactoryAddress,
    arguments: payload.arguments,
    libraries: {
      FundsTransfer: FundsTransfer.address,
      PositionHelpers: PositionHelpers.address,
      BorrowerLogic: BorrowerLogic.address,
      LenderLogic: LenderLogic.address,
      RCLValidation: RCLValidation.address,
    },
    revolvingCreditLine: {
      abi: rclArtifact.abi,
    },
    custodian: {
      abi: custodianArtifact.abi,
    },
    rolesManager: {
      abi: rolesManagerArtifact.abi,
    },
    feesController: {
      abi: feesControllerArtifact.abi,
    },
    populatedTransaction: payload.populatedTransaction,
    createdAt: new Date().toISOString(),
  }
  const content = JSON.stringify(data, null, 4)
  await fs.writeFile(`${path}/${name}.json`, content)
}

export async function confirmRevolvingCreditLine(
  hre: HardhatRuntimeEnvironment,
  name: string,
  network: ethers.Network,
): Promise<
  | { status: 'notFound'; configuration: PendingRevolvingCreditLine | ConfirmedRevolvingCreditLine }
  | { status: 'alreadyDone'; configuration: ConfirmedRevolvingCreditLine }
  | { status: 'success'; configuration: ConfirmedRevolvingCreditLine }
> {
  const addendum = getHardhatNetworkName()
  const path = `deployments/${addendum}/revolving-credit-line/${name}.json`
  const content = await fs.readFile(path, 'utf8')
  const configuration: PendingRevolvingCreditLine | ConfirmedRevolvingCreditLine = JSON.parse(content)

  const accounts = await hre.getNamedAccounts()

  const factoryRegistry = FactoryRegistryFactory.connect(configuration.factoryRegistry, hre.ethers.provider)
  const revolvingCreditLineAddress = await factoryRegistry.productInstances(configuration.instanceId)
  if (revolvingCreditLineAddress === ethers.ZeroAddress) {
    return { status: 'notFound', configuration }
  }
  const revolvingCreditLine = RevolvingCreditLineFactory.connect(revolvingCreditLineAddress, hre.ethers.provider)
  const custodianAddress = await revolvingCreditLine.CUSTODIAN()
  const rolesManagerAddress = await revolvingCreditLine.getRolesManager()
  const feesControllerAddress = await revolvingCreditLine.FEES_CONTROLLER()

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Revolving Credit Line', {
      address: revolvingCreditLineAddress,
      constructorArguments: [
        rolesManagerAddress,
        custodianAddress,
        feesControllerAddress,
        configuration.arguments.parametersConfig.bytes,
        configuration.arguments.name,
        configuration.arguments.symbol,
      ],
      libraries: configuration.libraries,
    })
    await verifyContract(hre, 'Custodian', {
      address: custodianAddress,
      constructorArguments: [rolesManagerAddress, configuration.arguments.token],
    })
    await verifyContract(hre, 'Pool Token Fees Controller', {
      address: feesControllerAddress,
      constructorArguments: [
        rolesManagerAddress,
        configuration.arguments.feesConfig.withdrawalFeesPercentage,
        configuration.arguments.feesConfig.exitFeesInflectionThreshold,
        configuration.arguments.feesConfig.exitFeesMaxPercentage,
        configuration.arguments.feesConfig.exitFeesInflectionPercentage,
        configuration.arguments.feesConfig.exitFeesMaxPercentage,
        configuration.arguments.feesConfig.borrowingFeesPercentage,
        configuration.arguments.feesConfig.interestFeesPercentage,
      ],
    })
    await verifyContract(hre, 'Roles Manager', {
      address: rolesManagerAddress,
      constructorArguments: [configuration.arguments.governance],
    })
  }

  if (configuration.status === 'confirmed')
    return {
      status: 'success',
      configuration,
    }

  const updatedConfiguration: ConfirmedRevolvingCreditLine = {
    ...configuration,
    status: 'confirmed',
    revolvingCreditLine: {
      address: revolvingCreditLineAddress,
      abi: configuration.revolvingCreditLine.abi,
    },
    custodian: {
      address: custodianAddress,
      abi: configuration.custodian.abi,
    },
    rolesManager: {
      address: rolesManagerAddress,
      abi: configuration.rolesManager.abi,
    },
    feesController: {
      address: feesControllerAddress,
      abi: configuration.feesController.abi,
    },
    confirmedAt: new Date().toISOString(),
  }
  const updatedContent = JSON.stringify(updatedConfiguration, null, 4)
  await fs.writeFile(path, updatedContent)

  return { status: 'success', configuration: updatedConfiguration }
}
