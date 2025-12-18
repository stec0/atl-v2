import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import {
  AllowedToken,
  checkSigner,
  confirm,
  confirmDeployer,
  dayToSeconds,
  getHardhatNetworkName,
  retrieveLatestFactoryRegistry,
  ZAddress,
  ZNumber,
  ZPercentage,
  ZToken,
} from '../utils'
import { ERC20Factory, FactoryRegistryFactory, IProductFactoryFactory } from '../../releases-typings'
import { ethers } from 'ethers'
import { confirmRevolvingCreditLine, registerPendingRevolvingCreditLine } from './utils'

export async function revolvingCreditLineDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Revolving Credit Line \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      productId: z.string().min(1),
      factoryRegistry: ZAddress.or(z.undefined()),
      // Custodian
      token: ZToken,
      // Fees
      withdrawalFeesPercentage: ZPercentage,
      exitFeesInflectionThreshold: ZPercentage,
      exitFeesMinPercentage: ZPercentage,
      exitFeesInflectionPercentage: ZPercentage,
      exitFeesMaxPercentage: ZPercentage,
      borrowingFeesPercentage: ZPercentage,
      interestFeesPercentage: ZPercentage,
      // Pool parameters
      maxBorrowableAmount: ZNumber,
      minRate: ZPercentage,
      maxRate: ZPercentage,
      rateSpacing: ZPercentage,
      repaymentPeriodDuration: ZNumber,
      loanDuration: ZNumber,
      lateInterestFeesRate: ZNumber,
      minDepositAmount: ZNumber,
      // ERC721 params
      positionName: z.string().min(1),
      positionSymbol: z.string().min(1),
      // Else
      dev: z.boolean().default(false),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  const network = await hre.ethers.provider.getNetwork()

  let factoryRegistry = parsingResult.data.factoryRegistry
  if (!factoryRegistry) {
    const latestFactoryRegistry = await retrieveLatestFactoryRegistry()
    if (!latestFactoryRegistry) {
      console.error(
        `❌ Unable to retrieve previous deployed factory on hardhat network ${getHardhatNetworkName()} with chain ID ${
          network.chainId
        }.\nPlease make sure to have deployed a factory registry.\nLearn more with \`yarn cli factory deploy-registry -h\``,
      )
      process.exit(1)
    }
    factoryRegistry = latestFactoryRegistry.proxy
  }

  await deployRevolvingCreditLine(hre, {
    factoryRegistry,
    instanceId: parsingResult.data.instanceId,
    productId: parsingResult.data.productId,
    token: parsingResult.data.token,
    feeConfig: {
      withdrawalFeesPercentage: parsingResult.data.withdrawalFeesPercentage,
      exitFeesInflectionThreshold: parsingResult.data.exitFeesInflectionThreshold,
      exitFeesMinPercentage: parsingResult.data.exitFeesMinPercentage,
      exitFeesInflectionPercentage: parsingResult.data.exitFeesInflectionPercentage,
      exitFeesMaxPercentage: parsingResult.data.exitFeesMaxPercentage,
      borrowingFeesPercentage: parsingResult.data.borrowingFeesPercentage,
      interestFeesPercentage: parsingResult.data.interestFeesPercentage,
    },
    parametersConfig: {
      maxBorrowableAmount: parsingResult.data.maxBorrowableAmount,
      minRate: parsingResult.data.minRate,
      maxRate: parsingResult.data.maxRate,
      rateSpacing: parsingResult.data.rateSpacing,
      repaymentPeriodDuration: parsingResult.data.repaymentPeriodDuration,
      loanDuration: parsingResult.data.loanDuration,
      lateInterestFeesRate: parsingResult.data.lateInterestFeesRate,
      minDepositAmount: parsingResult.data.minDepositAmount,
    },
    positionConfig: {
      name: parsingResult.data.positionName,
      symbol: parsingResult.data.positionSymbol,
    },
    shouldSendTransaction: parsingResult.data.dev,
  })

  console.log('\n✅ Successfully ran deployment script of the Revolving Credit Line \n')
}

type DeployRevolvingCreditLine = {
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
  parametersConfig: {
    maxBorrowableAmount: number
    minRate: number
    maxRate: number
    rateSpacing: number
    repaymentPeriodDuration: number
    loanDuration: number
    lateInterestFeesRate: number
    minDepositAmount: number
  }
  positionConfig: {
    name: string
    symbol: string
  }
  productId: string

  shouldSendTransaction: boolean
}
async function deployRevolvingCreditLine(
  hre: HardhatRuntimeEnvironment,
  {
    factoryRegistry: factoryRegistryProxyAddress,
    instanceId,
    token,
    productId,
    feeConfig,
    parametersConfig,
    positionConfig,
    shouldSendTransaction,
  }: DeployRevolvingCreditLine,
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

  const rclFactoryAddress = await factoryRegistry.productFactories(formattedProductId)
  if (rclFactoryAddress === ethers.ZeroAddress) {
    console.error(
      `❌ Unable to retrieve Revolving Credit Line Factory on hardhat network ${getHardhatNetworkName()} with chain ID ${
        network.chainId
      }.\nPlease make sure to have deployed a revolving credit line factory.\nLearn more with \`yarn cli factory deploy-registry -h\``,
    )
    process.exit(1)
  }

  const existingInstance = await factoryRegistry.productInstances(instanceId)
  if (existingInstance !== ethers.ZeroAddress) {
    console.error(
      `\n❌ Revolving Credit Line with ID ${instanceId} is already registered. Please, choose another ID. Deployment is aborted.\n`,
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

  const revolvingCreditLineFactory = IProductFactoryFactory.connect(rclFactoryAddress, hre.ethers.provider)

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
    parametersConfig: {
      maxBorrowableAmount: ethers.parseUnits(parametersConfig.maxBorrowableAmount.toString(), decimals),
      minRate: ethers.parseUnits(parametersConfig.minRate.toString(), decimals - BigInt(2)),
      maxRate: ethers.parseUnits(parametersConfig.maxRate.toString(), decimals - BigInt(2)),
      rateSpacing: ethers.parseUnits(parametersConfig.rateSpacing.toString(), decimals - BigInt(2)),
      repaymentPeriodDuration: dayToSeconds(parametersConfig.repaymentPeriodDuration),
      loanDuration: dayToSeconds(parametersConfig.loanDuration),
      lateInterestFeesRate: ethers.parseUnits(parametersConfig.lateInterestFeesRate.toString(), decimals - BigInt(2)),
      minDepositAmount: ethers.parseUnits(parametersConfig.minDepositAmount.toString(), decimals),
    },
    positionConfig,
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${await factoryRegistry.getAddress()}
        Governance address: ${governance} (derived from factory registry)
        -----
        Product identifier: ${productId}
        Revolving Credit Line Factory: ${await revolvingCreditLineFactory.getAddress()}
        ------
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
        Parameters:
          Max borrowable amount: ${
            parametersConfig.maxBorrowableAmount
          } ${symbol} (${formattedParameters.parametersConfig.maxBorrowableAmount.toString()})
          Min rate: ${parametersConfig.minRate}% per year (${formattedParameters.parametersConfig.minRate.toString()})
          Max rate: ${parametersConfig.maxRate}% per year (${formattedParameters.parametersConfig.maxRate.toString()})
          Rate spacing: ${
            parametersConfig.rateSpacing
          }% per year (${formattedParameters.parametersConfig.rateSpacing.toString()})
          Repayment period duration: ${parametersConfig.repaymentPeriodDuration} days (${
            formattedParameters.parametersConfig.repaymentPeriodDuration
          } seconds)
          Loan duration: ${parametersConfig.loanDuration} days (${
            formattedParameters.parametersConfig.loanDuration
          } seconds)
          Late repayment fees rate: ${
            parametersConfig.lateInterestFeesRate
          }% per year (${formattedParameters.parametersConfig.lateInterestFeesRate.toString()})
          Minimum deposit amount: ${
            parametersConfig.minDepositAmount
          } ${symbol} (${formattedParameters.parametersConfig.minDepositAmount.toString()})
        -----
        Position:
          ERC721 Name: ${positionConfig.name}
          ERC721 SYMBOL: ${positionConfig.symbol}


        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const custodianConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(['address'], [tokenAddress])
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
  const parametersConfigBytes = ethers.AbiCoder.defaultAbiCoder().encode(
    ['uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256', 'uint256'],
    [
      formattedParameters.parametersConfig.maxBorrowableAmount,
      formattedParameters.parametersConfig.minRate,
      formattedParameters.parametersConfig.maxRate,
      formattedParameters.parametersConfig.rateSpacing,
      formattedParameters.parametersConfig.repaymentPeriodDuration,
      formattedParameters.parametersConfig.loanDuration,
      formattedParameters.parametersConfig.lateInterestFeesRate,
      formattedParameters.parametersConfig.minDepositAmount,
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
      parametersConfigBytes,
      '0x',
      formattedParameters.positionConfig.name,
      formattedParameters.positionConfig.symbol,
    )
    .catch((err: any) => {
      console.error(err)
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
        parametersConfigBytes,
        '0x',
        formattedParameters.positionConfig.name,
        formattedParameters.positionConfig.symbol,
      )
    console.log('\n✔️ Here is the populated transaction for deploying the Revolving Credit Line: ', {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      revolvingCreditLineAddress: await revolvingCreditLineFactory.getAddress(),
      governance,
      custodianConfigs: {
        token,
      },
      feeConfig: formattedParameters.feeConfig,
      parametersConfig: formattedParameters.parametersConfig,
      positionConfig: formattedParameters.positionConfig,
      populatedTransaction,
    })

    await registerPendingRevolvingCreditLine(hre, instanceId, network, {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      rclFactoryAddress: await revolvingCreditLineFactory.getAddress(),
      arguments: {
        governance,
        custodianConfig: {
          tokenAddress: tokenAddress,
          bytes: custodianConfigBytes,
        },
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
        parametersConfig: {
          maxBorrowableAmount: formattedParameters.parametersConfig.maxBorrowableAmount.toString(),
          minRate: formattedParameters.parametersConfig.minRate.toString(),
          maxRate: formattedParameters.parametersConfig.maxRate.toString(),
          rateSpacing: formattedParameters.parametersConfig.rateSpacing.toString(),
          repaymentPeriodDuration: formattedParameters.parametersConfig.repaymentPeriodDuration,
          loanDuration: formattedParameters.parametersConfig.loanDuration,
          lateInterestFeesRate: formattedParameters.parametersConfig.lateInterestFeesRate.toString(),
          minDepositAmount: formattedParameters.parametersConfig.minDepositAmount.toString(),
          bytes: parametersConfigBytes,
        },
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
        parametersConfigBytes,
        '0x',
        formattedParameters.positionConfig.name,
        formattedParameters.positionConfig.symbol,
      )
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await registerPendingRevolvingCreditLine(hre, instanceId, network, {
      instanceId,
      productId,
      factoryRegistryAddress: await factoryRegistry.getAddress(),
      rclFactoryAddress: await revolvingCreditLineFactory.getAddress(),
      arguments: {
        governance,
        custodianConfig: {
          tokenAddress: tokenAddress,
          bytes: custodianConfigBytes,
        },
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
        parametersConfig: {
          maxBorrowableAmount: formattedParameters.parametersConfig.maxBorrowableAmount.toString(),
          minRate: formattedParameters.parametersConfig.minRate.toString(),
          maxRate: formattedParameters.parametersConfig.maxRate.toString(),
          rateSpacing: formattedParameters.parametersConfig.rateSpacing.toString(),
          repaymentPeriodDuration: formattedParameters.parametersConfig.repaymentPeriodDuration,
          loanDuration: formattedParameters.parametersConfig.loanDuration,
          lateInterestFeesRate: formattedParameters.parametersConfig.lateInterestFeesRate.toString(),
          minDepositAmount: formattedParameters.parametersConfig.minDepositAmount.toString(),
          bytes: parametersConfigBytes,
        },
        name: positionConfig.name,
        symbol: positionConfig.symbol,
        token: tokenAddress,
      },
    })

    await tx.wait()

    const confirmation = await confirmRevolvingCreditLine(hre, instanceId, network)
    if (confirmation.status === 'notFound') {
      console.warn(
        `\n❌ An error occured, Revolving Credit Line ${instanceId} has not been found on chain. Please try \`yarn cli rcl confirm -h\` in order to properly confirm this deployment in this folder. \n`,
      )
      process.exit(0)
    }

    console.log(
      `\n✔️ Transaction has been included in a mined block. The Revolving Credit Line has been deployed at address ${confirmation.configuration.revolvingCreditLine.address} and the Pool Custodian at address ${confirmation.configuration.custodian.address}`,
    )
  }
}
