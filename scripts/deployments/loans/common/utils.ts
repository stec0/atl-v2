import { JsonFragment } from '@ethersproject/abi'
import { ethers } from 'ethers'
import { HardhatRuntimeEnvironment } from 'hardhat/types'
import * as fs from 'fs/promises'
import {
  ERC20Factory,
  FactoryRegistryFactory,
  IProductFactory,
  IProductFactoryFactory,
  Loan,
  LoanFactory,
} from '../../../releases-typings'
import {
  ActionPayload,
  AllowedToken,
  checkSigner,
  confirm,
  confirmDeployer,
  ContractName,
  dayToSeconds,
  deriveFactoryDependenciesVersions,
  ensureFolderExistence,
  findFactoryRelease,
  getAvailableVersionEqualOrBelow,
  getHardhatNetworkName,
  InstanceScriptPayload,
  Methods,
  retrieveReleasedContractArtifact,
  runInstanceScript,
  runOperatedInstanceScript,
  RunOperatedInstanceScriptPayload,
  verifyContract,
} from '../../utils'

export type LoanActionPayload = ActionPayload<'loan'>

export async function runGovernanceLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'loan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  scriptPayload: RunOperatedInstanceScriptPayload<'loan', TContractName, TMethod>,
) {
  await runOperatedLoanScript(hre, payload, (actionPayload) => actionPayload.governance, scriptPayload)
}

export async function runBorrowerLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'loan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<'loan', TContractName, TMethod>,
) {
  await runOperatedLoanScript(hre, { ...payload, shouldSendTransaction: true }, payload.borrower, scriptPayload)
}

async function runOperatedLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'loan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: LoanActionPayload) => Promise<string> | string),
  scriptPayload: RunOperatedInstanceScriptPayload<'loan', TContractName, TMethod>,
) {
  await runOperatedInstanceScript(hre, 'loan', payload, operatorAddress, scriptPayload)
}

export function runLoanScript(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  action: (hre: HardhatRuntimeEnvironment, actionPayload: LoanActionPayload) => Promise<void>,
) {
  return runInstanceScript(hre, 'loan', payload, action)
}

const loanMetadata = {
  bulletLoan: {
    label: 'Bullet Loan',
    contractName: 'Bullet',
    folderPath: 'bullet-loan',
  },
  couponBulletLoan: {
    label: 'Coupon Bullet Loan',
    contractName: 'CouponBullet',
    folderPath: 'coupon-bullet-loan',
  },
  installmentLoan: {
    label: 'Installment Loan',
    contractName: 'InstallmentLoan',
    folderPath: 'installment-loan',
  },
} as const
type LoanType = keyof typeof loanMetadata

type DeployLoan = {
  factoryRegistry: string
  instanceId: string
  token: AllowedToken
  feeConfig: {
    withdrawalFeesPercentage: number
    exitFeesInflectionThreshold: number
    exitFeesMinPercentage: number
    exitFeesInflectionPercentage: number
    exitFeesMaxPercentage: number
    borrowingFeesPercentage: number
    interestFeesPercentage: number
  }
  ratesAndAmountsConfig: {
    minRate: number
    maxRate: number
    rateSpacing: number
    targetOriginationAmount: number
    lateInterestFeesRate: number
    cancellationFeesPercentage: number
    minDepositAmount: number
    minOriginationAmount: number
  }
  durationsConfig: {
    loanDuration: number
    repaymentPeriodDuration: number
    originationPeriodDuation: number
    bookBuildingDuration: number
    paymentPeriodDuration: number
  }
  positionConfig: {
    name: string
    symbol: string
  }
  productId: string

  shouldSendTransaction: boolean
}
export async function deployLoan(
  hre: HardhatRuntimeEnvironment,
  loanType: LoanType,
  {
    factoryRegistry: factoryRegistryProxyAddress,
    instanceId,
    token,
    productId,
    feeConfig,
    ratesAndAmountsConfig,
    durationsConfig,
    positionConfig,
    shouldSendTransaction,
  }: DeployLoan,
) {
  const network = await hre.ethers.provider.getNetwork()

  const accounts = await hre.getNamedAccounts()

  const tokenAddress = accounts[token]
  if (!tokenAddress) {
    console.error(
      `❌ Unable to retrieve token ${token} on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have properly configured the addresses in hardhat.config.ts.\n`,
    )
    process.exit(1)
  }

  const factoryRegistry = FactoryRegistryFactory.connect(factoryRegistryProxyAddress, hre.ethers.provider)

  const formattedProductId = ethers.encodeBytes32String(productId)
  const factoryAddress = await factoryRegistry.productFactories(formattedProductId)
  if (factoryAddress === ethers.ZeroAddress) {
    console.error(
      `❌ Unable to retrieve the Loan Factory on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have deployed a bullet loan factory.\nLearn more with \`yarn cli factory -h\``,
    )
    process.exit(1)
  }

  const existingInstance = await factoryRegistry.productInstances(instanceId)
  if (existingInstance !== ethers.ZeroAddress) {
    console.error(
      `\n❌ Product instance with ID ${instanceId} is already registered. Please, choose another ID. Deployment is aborted.\n`,
    )
    process.exit(1)
  }

  const deployer = accounts.deployer
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }
  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const erc20 = ERC20Factory.connect(tokenAddress, hre.ethers.provider)

  const symbol = await erc20.symbol()
  const decimals = await erc20.decimals()

  const factory: IProductFactory = IProductFactoryFactory.connect(factoryAddress, hre.ethers.provider)

  const governance = await factoryRegistry.owner()

  const formattedParameters = {
    feeConfig: {
      withdrawalFeesPercentage: ethers.parseUnits(feeConfig.withdrawalFeesPercentage.toString(), decimals - BigInt(2)),
      exitFeesInflectionThreshold: ethers.parseUnits(
        feeConfig.exitFeesInflectionThreshold.toString(),
        decimals - BigInt(2),
      ),
      exitFeesMinPercentage: ethers.parseUnits(feeConfig.exitFeesMinPercentage.toString(), decimals - BigInt(2)),
      exitFeesInflectionPercentage: ethers.parseUnits(
        feeConfig.exitFeesInflectionPercentage.toString(),
        decimals - BigInt(2),
      ),
      exitFeesMaxPercentage: ethers.parseUnits(feeConfig.exitFeesMaxPercentage.toString(), decimals - BigInt(2)),
      borrowingFeesPercentage: ethers.parseUnits(feeConfig.borrowingFeesPercentage.toString(), decimals - BigInt(2)),
      interestFeesPercentage: ethers.parseUnits(feeConfig.interestFeesPercentage.toString(), decimals - BigInt(2)),
    },
    ratesAndAmountsConfig: {
      minRate: ethers.parseUnits(ratesAndAmountsConfig.minRate.toString(), decimals - BigInt(2)),
      maxRate: ethers.parseUnits(ratesAndAmountsConfig.maxRate.toString(), decimals - BigInt(2)),
      rateSpacing: ethers.parseUnits(ratesAndAmountsConfig.rateSpacing.toString(), decimals - BigInt(2)),
      targetOriginationAmount: ethers.parseUnits(ratesAndAmountsConfig.targetOriginationAmount.toString(), decimals),
      lateInterestFeesRate: ethers.parseUnits(
        ratesAndAmountsConfig.lateInterestFeesRate.toString(),
        decimals - BigInt(2),
      ),
      cancellationFeesPercentage: ethers.parseUnits(
        ratesAndAmountsConfig.cancellationFeesPercentage.toString(),
        decimals - BigInt(2),
      ),
      minDepositAmount: ethers.parseUnits(ratesAndAmountsConfig.minDepositAmount.toString(), decimals),
      minOriginationAmount: ethers.parseUnits(ratesAndAmountsConfig.minOriginationAmount.toString(), decimals),
    },
    durationsConfig: {
      loanDuration: dayToSeconds(durationsConfig.loanDuration),
      repaymentPeriodDuration: dayToSeconds(durationsConfig.repaymentPeriodDuration),
      originationPeriodDuation: dayToSeconds(durationsConfig.originationPeriodDuation),
      bookBuildingDuration: dayToSeconds(durationsConfig.bookBuildingDuration),
      paymentPeriodDuration: dayToSeconds(durationsConfig.paymentPeriodDuration),
    },
    positionConfig,
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${await factoryRegistry.getAddress()}
        Governance address: ${governance} (derived from factory registry)
        -----
        Product identifier: ${productId}
        Factory: ${await factory.getAddress()}
        ------
        Loan type: ${loanMetadata[loanType].label}
        Instance identifier: ${instanceId}
        -----
        Custodian:
          Token: 
            Name: ${token}
            Symbol: ${symbol}
            Address: ${tokenAddress}
            Decimals: ${decimals}
        -----
        Fees:
          Withdrawal fees percentage: ${
            feeConfig.withdrawalFeesPercentage
          }% (${formattedParameters.feeConfig.withdrawalFeesPercentage.toString()})
          Exit fees inflection Threshold: ${
            feeConfig.exitFeesInflectionThreshold
          }% (${formattedParameters.feeConfig.exitFeesInflectionThreshold.toString()})
          Exit fees min percentage: ${
            feeConfig.exitFeesMinPercentage
          }% (${formattedParameters.feeConfig.exitFeesMinPercentage.toString()})
          Exit fees inflection percentage: ${
            feeConfig.exitFeesInflectionPercentage
          }% (${formattedParameters.feeConfig.exitFeesInflectionPercentage.toString()})
          Exit fees max percentage: ${
            feeConfig.exitFeesMaxPercentage
          }% (${formattedParameters.feeConfig.exitFeesMaxPercentage.toString()})
          Borrowing fees percentage: ${
            feeConfig.borrowingFeesPercentage
          }% (${formattedParameters.feeConfig.borrowingFeesPercentage.toString()})
          Repayment fees percentage: ${
            feeConfig.interestFeesPercentage
          }% (${formattedParameters.feeConfig.interestFeesPercentage.toString()})
        -----
        Rates and Amounts Configuration:
          Min rate: ${
            ratesAndAmountsConfig.minRate
          }% per year (${formattedParameters.ratesAndAmountsConfig.minRate.toString()})
          Max rate: ${
            ratesAndAmountsConfig.maxRate
          }% per year (${formattedParameters.ratesAndAmountsConfig.maxRate.toString()})
          Rate spacing: ${
            ratesAndAmountsConfig.rateSpacing
          }% per year (${formattedParameters.ratesAndAmountsConfig.rateSpacing.toString()})
          Target origination amount: ${
            ratesAndAmountsConfig.targetOriginationAmount
          } ${symbol} (${formattedParameters.ratesAndAmountsConfig.targetOriginationAmount.toString()})
          Late repayment fees rate: ${
            ratesAndAmountsConfig.lateInterestFeesRate
          }% per year (${formattedParameters.ratesAndAmountsConfig.lateInterestFeesRate.toString()})
          Cancellation fees percentage: ${
            ratesAndAmountsConfig.cancellationFeesPercentage
          }% (${formattedParameters.ratesAndAmountsConfig.cancellationFeesPercentage.toString()})
          Minimum deposit amount: ${
            ratesAndAmountsConfig.minDepositAmount
          } ${symbol} (${formattedParameters.ratesAndAmountsConfig.minDepositAmount.toString()})
          Minimum origination amount: ${
            ratesAndAmountsConfig.minOriginationAmount
          } ${symbol} (${formattedParameters.ratesAndAmountsConfig.minOriginationAmount.toString()})
        -----
        Durations Configuration:
          Loan duration: ${durationsConfig.loanDuration} days (${
            formattedParameters.durationsConfig.loanDuration
          } seconds)
          Repayment period duration: ${durationsConfig.repaymentPeriodDuration} days (${
            formattedParameters.durationsConfig.repaymentPeriodDuration
          } seconds)
          Origination period duration: ${durationsConfig.originationPeriodDuation} days (${
            formattedParameters.durationsConfig.originationPeriodDuation
          } seconds)
          Book building period duration: ${durationsConfig.bookBuildingDuration} days (${
            formattedParameters.durationsConfig.bookBuildingDuration
          } seconds)
          Payment period duration: ${durationsConfig.paymentPeriodDuration} days (${
            formattedParameters.durationsConfig.paymentPeriodDuration
          } seconds)
        -----
        Position:
          ERC721 Name: ${positionConfig.name}
          ERC721 SYMBOL: ${positionConfig.symbol}


        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const custodianConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(
    ['address', 'address', 'address'],
    [tokenAddress],
  )
  const feeConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(
    ['uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256'],
    [
      formattedParameters.feeConfig.withdrawalFeesPercentage,
      formattedParameters.feeConfig.exitFeesInflectionThreshold,
      formattedParameters.feeConfig.exitFeesMinPercentage,
      formattedParameters.feeConfig.exitFeesInflectionPercentage,
      formattedParameters.feeConfig.exitFeesMaxPercentage,
      formattedParameters.feeConfig.borrowingFeesPercentage,
      formattedParameters.feeConfig.interestFeesPercentage,
    ],
  )
  const ratesAndAmountsConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(
    ['uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256'],
    [
      formattedParameters.ratesAndAmountsConfig.minRate,
      formattedParameters.ratesAndAmountsConfig.maxRate,
      formattedParameters.ratesAndAmountsConfig.rateSpacing,
      formattedParameters.ratesAndAmountsConfig.targetOriginationAmount,
      formattedParameters.ratesAndAmountsConfig.lateInterestFeesRate,
      formattedParameters.ratesAndAmountsConfig.cancellationFeesPercentage,
      formattedParameters.ratesAndAmountsConfig.minDepositAmount,
      formattedParameters.ratesAndAmountsConfig.minOriginationAmount,
    ],
  )

  const durationsConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(
    ['uint256', 'uint256', 'uint256', 'uint256', 'uint256'],
    [
      formattedParameters.durationsConfig.loanDuration,
      formattedParameters.durationsConfig.repaymentPeriodDuration,
      formattedParameters.durationsConfig.originationPeriodDuation,
      formattedParameters.durationsConfig.bookBuildingDuration,
      formattedParameters.durationsConfig.paymentPeriodDuration,
    ],
  )

  const governanceSigner = await hre.ethers.getSigner(governance)
  await factoryRegistry
    .connect(governanceSigner)
    .deployProductInstance.staticCall(
      formattedProductId,
      instanceId,
      custodianConfigBytes,
      feeConfigBytes,
      ratesAndAmountsConfigBytes,
      durationsConfigBytes,
      formattedParameters.positionConfig.name,
      formattedParameters.positionConfig.symbol,
    )
    .catch((err: any) => {
      console.error(
        `\n❌ The transaction for deploying the product instance will fail.
    
    Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
    
    The governance address is ${governance}.
    
    Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await factoryRegistry
      .connect(governanceSigner)
      .deployProductInstance.populateTransaction(
        formattedProductId,
        instanceId,
        custodianConfigBytes,
        feeConfigBytes,
        ratesAndAmountsConfigBytes,
        durationsConfigBytes,
        formattedParameters.positionConfig.name,
        formattedParameters.positionConfig.symbol,
      )
    console.log('\n✔️ Here is the populated transaction for deploying the Loan instance: ', {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      factoryAddress: await factory.getAddress(),
      governance,
      custodianConfigs: {
        token,
      },
      feeConfig: formattedParameters.feeConfig,
      ratesAndAmountsConfig: formattedParameters.ratesAndAmountsConfig,
      durationsConfig: formattedParameters.durationsConfig,
      positionConfig: formattedParameters.positionConfig,
      populatedTransaction,
    })

    await registerPendingLoan(hre, loanType, instanceId, network, {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      factoryAddress: await factory.getAddress(),
      arguments: {
        governance,
        feesConfig: {
          withdrawalFeesPercentage: formattedParameters.feeConfig.withdrawalFeesPercentage.toString(),
          exitFeesInflectionThreshold: formattedParameters.feeConfig.exitFeesInflectionThreshold.toString(),
          exitFeesMinPercentage: formattedParameters.feeConfig.exitFeesMinPercentage.toString(),
          exitFeesInflectionPercentage: formattedParameters.feeConfig.exitFeesInflectionPercentage.toString(),
          exitFeesMaxPercentage: formattedParameters.feeConfig.exitFeesMaxPercentage.toString(),
          borrowingFeesPercentage: formattedParameters.feeConfig.borrowingFeesPercentage.toString(),
          interestFeesPercentage: formattedParameters.feeConfig.interestFeesPercentage.toString(),
          bytes: feeConfigBytes,
        },
        custodianConfigBytes,
        ratesAndAmountsConfigBytes,
        durationsConfigBytes,
        name: positionConfig.name,
        symbol: positionConfig.symbol,
        token: tokenAddress,
      },
      populatedTransaction,
    })
  } else {
    const signer = await checkSigner(hre, governance)
    if (!signer) {
      console.error(
        `\n❌ Unable to perform basic operation with governance signer. Expected address is ${governance}.
    Please make sure you have configured the proper address to do this transaction.
    `,
      )
      process.exit(1)
    }
    const tx = await factoryRegistry
      .connect(signer)
      .deployProductInstance(
        formattedProductId,
        instanceId,
        custodianConfigBytes,
        feeConfigBytes,
        ratesAndAmountsConfigBytes,
        durationsConfigBytes,
        formattedParameters.positionConfig.name,
        formattedParameters.positionConfig.symbol,
      )
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await registerPendingLoan(hre, loanType, instanceId, network, {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      factoryAddress: await factory.getAddress(),
      arguments: {
        governance,
        custodianConfigBytes,
        feesConfig: {
          withdrawalFeesPercentage: formattedParameters.feeConfig.withdrawalFeesPercentage.toString(),
          exitFeesInflectionThreshold: formattedParameters.feeConfig.exitFeesInflectionThreshold.toString(),
          exitFeesMinPercentage: formattedParameters.feeConfig.exitFeesMinPercentage.toString(),
          exitFeesInflectionPercentage: formattedParameters.feeConfig.exitFeesInflectionPercentage.toString(),
          exitFeesMaxPercentage: formattedParameters.feeConfig.exitFeesMaxPercentage.toString(),
          borrowingFeesPercentage: formattedParameters.feeConfig.borrowingFeesPercentage.toString(),
          interestFeesPercentage: formattedParameters.feeConfig.interestFeesPercentage.toString(),
          bytes: feeConfigBytes,
        },
        ratesAndAmountsConfigBytes,
        durationsConfigBytes,
        name: positionConfig.name,
        symbol: positionConfig.symbol,
        token: tokenAddress,
      },
    })

    await tx.wait()

    const confirmation = await confirmLoan(hre, loanType, instanceId, network)
    if (confirmation.status === 'notFound') {
      console.warn(
        `\n❌ An error occured, Loan ${instanceId} has not been found on chain. Please try the confirmation script in order to properly confirm this deployment in this folder. \n`,
      )
      process.exit(0)
    }

    console.log(
      `\n✔️ Transaction has been included in a mined block. The Loan instance has been deployed at address ${confirmation.configuration.pool.address} and the Pool Custodian at address ${confirmation.configuration.custodian.address}`,
    )
  }
}

type LoanArguments = {
  governance: string
  custodianConfigBytes: string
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
  ratesAndAmountsConfigBytes: string
  durationsConfigBytes: string
  name: string
  symbol: string
  token: string
}

type PendingLoan = {
  _comment: string
  status: 'pending'
  instanceId: string
  productId: string
  factoryRegistry: string
  factory: string
  arguments: LoanArguments
  libraries: {
    LoanLogic: string
    FundsTransfer: string
  }
  pool: {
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

type ConfirmedLoan = {
  _comment: string
  status: 'confirmed'
  instanceId: string
  productId: string
  factoryRegistry: string
  factory: string
  arguments: LoanArguments
  libraries: {
    LoanLogic: string
    FundsTransfer: string
  }
  pool: {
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

type RegisterPendingLoan = {
  instanceId: string
  productId: string
  factoryRegistryAddress: string
  factoryAddress: string
  arguments: LoanArguments
  populatedTransaction?: ethers.ContractTransaction
}
async function registerPendingLoan(
  hre: HardhatRuntimeEnvironment,
  loanType: LoanType,
  name: string,
  network: ethers.Network,
  payload: RegisterPendingLoan,
) {
  const factoryVersion = await findFactoryRelease(hre, payload.factoryAddress)
  if (!factoryVersion) {
    console.error(
      `❌ Unable to retrieve factory version for factory ${
        payload.factoryAddress
      } on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have deployed the factory.\n`,
    )
    process.exit(1)
  }
  const associatedContractVersions = await deriveFactoryDependenciesVersions(factoryVersion, [
    'LoanLogic',
    'FundsTransfer',
    'PoolCustodian',
    'StandardRolesManager',
    'PoolTokenFeesController',
  ])
  if (!associatedContractVersions) {
    console.error(
      `❌ Unable to retrieve associated contract versions for factory ${
        payload.factoryAddress
      } on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have deployed the factory.\n`,
    )
    process.exit(1)
  }

  const associatedPoolVersion = await getAvailableVersionEqualOrBelow(
    loanMetadata[loanType].contractName,
    factoryVersion,
  )
  if (!associatedPoolVersion) {
    console.error(
      `❌ Unable to retrieve pool version for factory ${
        payload.factoryAddress
      } on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have deployed the factory.\n`,
    )
    process.exit(1)
  }

  const loanLogic = await hre.deployments.get(`LoanLogic_${associatedContractVersions.LoanLogic}`)
  const fundsTransfer = await hre.deployments.get(`FundsTransfer_${associatedContractVersions.FundsTransfer}`)
  const poolArtifact = await retrieveReleasedContractArtifact(
    loanMetadata[loanType].contractName,
    associatedPoolVersion,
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
  const path = `deployments/${addendum}/${loanMetadata[loanType].folderPath}`
  await ensureFolderExistence(path)

  const data: PendingLoan = {
    _comment: `🐔 🐔 🐔 THIS FILE WAS AUTOMATICALLY GENERATED, modify at your own risk 🐔 🐔 🐔`,
    status: 'pending',
    instanceId: name,
    productId: payload.productId,
    factoryRegistry: payload.factoryRegistryAddress,
    factory: payload.factoryAddress,
    arguments: payload.arguments,
    libraries: {
      LoanLogic: loanLogic.address,
      FundsTransfer: fundsTransfer.address,
    },
    pool: {
      abi: poolArtifact.abi,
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

export async function confirmLoan(
  hre: HardhatRuntimeEnvironment,
  loanType: LoanType,
  name: string,
  network: ethers.Network,
): Promise<
  | { status: 'notFound'; configuration: PendingLoan | ConfirmedLoan }
  | { status: 'alreadyDone'; configuration: ConfirmedLoan }
  | { status: 'success'; configuration: ConfirmedLoan }
> {
  const addendum = getHardhatNetworkName()
  const folderPath = `deployments/${addendum}/${loanMetadata[loanType].folderPath}`
  await ensureFolderExistence(folderPath)
  const path = `${folderPath}/${name}.json`
  const content = await fs.readFile(path, 'utf8')
  const configuration: PendingLoan | ConfirmedLoan = JSON.parse(content)

  const factoryRegistry = FactoryRegistryFactory.connect(configuration.factoryRegistry, hre.ethers.provider)
  const poolAddress = await factoryRegistry.productInstances(configuration.instanceId)
  if (poolAddress === ethers.ZeroAddress) {
    return { status: 'notFound', configuration }
  }
  const loan = LoanFactory.connect(poolAddress, hre.ethers.provider) as Loan
  const custodianAddress = await loan.CUSTODIAN()
  const rolesManagerAddress = await loan.getRolesManager()
  const feesControllerAddress = await loan.FEES_CONTROLLER()

  if (network.name !== 'unknown') {
    await verifyContract(hre, loanMetadata[loanType].label, {
      address: poolAddress,
      constructorArguments: [
        rolesManagerAddress,
        custodianAddress,
        feesControllerAddress,
        configuration.arguments.ratesAndAmountsConfigBytes,
        configuration.arguments.durationsConfigBytes,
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

  const updatedConfiguration: ConfirmedLoan = {
    ...configuration,
    status: 'confirmed',
    pool: {
      address: poolAddress,
      abi: configuration.pool.abi,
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
