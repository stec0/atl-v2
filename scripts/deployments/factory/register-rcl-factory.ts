import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { ethers } from 'ethers'
import {
  confirm,
  ZAddress,
  retrieveLatestFactoryRegistry,
  confirmDeployer,
  checkSigner,
  verifyContract,
  getHardhatNetworkName,
  generateZReleasedContract,
  retrieveOrDeployReleasedContract,
  deriveFactoryDependenciesVersions,
} from '../utils'
import { FactoryRegistryFactory } from '../../releases-typings'
import { z } from 'zod'
import hre from 'hardhat'

export async function rclFactoryDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the RCL Factory \n')

  const parsingResult = await z
    .object({
      factoryRegistry: ZAddress.or(z.undefined()),
      productId: z.string().min(1),
      version: generateZReleasedContract('RCLFactory'),
      dev: z.boolean().default(false),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  let factoryRegistry = parsingResult.data.factoryRegistry
  if (!factoryRegistry) {
    const network = await hre.ethers.provider.getNetwork()
    const latestFactoryRegistry = await retrieveLatestFactoryRegistry()
    if (!latestFactoryRegistry) {
      console.error(
        `❌ Unable to retrieve previous deployed factory registry on hardhat network ${getHardhatNetworkName()} with chain ID ${
          network.chainId
        }.\nPlease make sure to have deployed a factory registry.\nLearn more with \`yarn cli factory deploy-registry -h\``,
      )
      process.exit(1)
    }
    factoryRegistry = latestFactoryRegistry.proxy
  }

  await deployRevolvingCreditLineFactory(hre, {
    factoryRegistry,
    productId: parsingResult.data.productId,
    shouldSendTransaction: parsingResult.data.dev,
    factoryVersion: parsingResult.data.version,
  })

  console.log('\n✅ Successfully ran deployment script of the Revolving Credit Line Factory \n')
}

type DeployRevolvingCreditLineFactory = {
  factoryRegistry: string
  productId: string
  shouldSendTransaction: boolean
  factoryVersion: string
}
async function deployRevolvingCreditLineFactory(
  hre: HardhatRuntimeEnvironment,
  {
    factoryRegistry: factoryRegistryProxyAddress,
    productId,
    shouldSendTransaction,
    factoryVersion,
  }: DeployRevolvingCreditLineFactory,
) {
  const { deployer } = await hre.getNamedAccounts()
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

  const formattedProductId = ethers.encodeBytes32String(productId)

  const factoryRegistry = FactoryRegistryFactory.connect(factoryRegistryProxyAddress, hre.ethers.provider)

  const existingProduct = await factoryRegistry.productFactories(formattedProductId)
  if (existingProduct !== ethers.ZeroAddress) {
    console.error(
      `\n❌ Product with ID ${productId} is already registered. Please, choose another ID. Deployment is aborted.\n`,
    )
    process.exit(1)
  }

  const network = await hre.ethers.provider.getNetwork()
  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const governance = await factoryRegistry.owner()
  const governanceSigner = await hre.ethers.getSigner(governance)
  const factoryRegistryAddress = await factoryRegistry.getAddress()

  const contractNames = [
    'AccrualsHelpers',
    'PositionHelpers',
    'BorrowerLogic',
    'LenderLogic',
    'FundsTransfer',
    'RCLValidation',
    'RevolvingCreditLineDeployer',
  ] as const
  const versions = await deriveFactoryDependenciesVersions(factoryVersion, contractNames)
  if (!versions) {
    console.error(`❌ Unable to find versions for ${contractNames.join(', ')} with version ${factoryVersion}`)
    process.exit(1)
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${factoryRegistryAddress}
        Governance address: ${governance} (derived from factory registry)
        Product identifier: ${productId}
        Formatted product identifier: ${formattedProductId}

        Contract versions:
          ${Object.entries(versions)
            .map(([name, version]) => `${name}: ${version}`)
            .join('\n          ')}

        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const accrualsHelpersAddress = await retrieveOrDeployReleasedContract(
    hre,
    'AccrualsHelpers',
    versions.AccrualsHelpers,
    {
      from: deployer,
    },
  )

  const positionHelpersAddress = await retrieveOrDeployReleasedContract(
    hre,
    'PositionHelpers',
    versions.PositionHelpers,
    {
      from: deployer,
      libraries: {
        AccrualsHelpers: accrualsHelpersAddress,
      },
    },
  )

  const borrowerLogicAddress = await retrieveOrDeployReleasedContract(hre, 'BorrowerLogic', versions.BorrowerLogic, {
    from: deployer,
    libraries: {
      AccrualsHelpers: accrualsHelpersAddress,
    },
  })

  const lenderLogicAddress = await retrieveOrDeployReleasedContract(hre, 'LenderLogic', versions.LenderLogic, {
    from: deployer,
    libraries: {
      AccrualsHelpers: accrualsHelpersAddress,
      BorrowerLogic: borrowerLogicAddress,
      PositionHelpers: positionHelpersAddress,
    },
  })

  const fundsTransferLibraryAddress = await retrieveOrDeployReleasedContract(
    hre,
    'FundsTransfer',
    versions.FundsTransfer,
    {
      from: deployer,
    },
  )

  const rclValidationAddress = await retrieveOrDeployReleasedContract(hre, 'RCLValidation', versions.RCLValidation, {
    from: deployer,
  })

  const revolvingCreditLineDeployerAddress = await retrieveOrDeployReleasedContract(
    hre,
    'RevolvingCreditLineDeployer',
    versions.RevolvingCreditLineDeployer,
    {
      from: deployer,
      libraries: {
        FundsTransfer: fundsTransferLibraryAddress,
        PositionHelpers: positionHelpersAddress,
        BorrowerLogic: borrowerLogicAddress,
        LenderLogic: lenderLogicAddress,
        RCLValidation: rclValidationAddress,
      },
    },
  )

  const rclFactoryAddress = await retrieveOrDeployReleasedContract(hre, 'RCLFactory', factoryVersion, {
    from: deployer,
    args: [factoryRegistryProxyAddress],
    libraries: {
      RevolvingCreditLineDeployer: revolvingCreditLineDeployerAddress,
    },
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Funds Transfer', { address: fundsTransferLibraryAddress })
    await verifyContract(hre, 'Accruals Helpers', { address: accrualsHelpersAddress })
    await verifyContract(hre, 'Position Helpers', {
      address: positionHelpersAddress,
      libraries: { AccrualsHelpers: accrualsHelpersAddress },
    })
    await verifyContract(hre, 'Borrower Logic', {
      address: borrowerLogicAddress,
      libraries: { AccrualsHelpers: accrualsHelpersAddress },
    })
    await verifyContract(hre, 'Lender Logic', {
      address: lenderLogicAddress,
      libraries: {
        AccrualsHelpers: accrualsHelpersAddress,
        BorrowerLogic: borrowerLogicAddress,
        PositionHelpers: positionHelpersAddress,
      },
    })
    await verifyContract(hre, 'Revolving Credit Line Deployer', {
      address: revolvingCreditLineDeployerAddress,
      libraries: {
        FundsTransfer: fundsTransferLibraryAddress,
        PositionHelpers: positionHelpersAddress,
        BorrowerLogic: borrowerLogicAddress,
        LenderLogic: lenderLogicAddress,
        RCLValidation: rclValidationAddress,
      },
    })
    await verifyContract(hre, 'Revolving Credit Line Factory', {
      address: rclFactoryAddress,
      constructorArguments: [factoryRegistryProxyAddress],
      libraries: {
        RevolvingCreditLineDeployer: revolvingCreditLineDeployerAddress,
      },
    })
  }

  await factoryRegistry
    .connect(governanceSigner)
    .registerProductFactory.staticCall(formattedProductId, rclFactoryAddress)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for registering the newly deployed Revolving Credit Line Factory will fail.

  Please make sure you have configured the proper address to do this transaction.

  The governance address is ${governance}.

  Once the issue solved, you can re-run this script to resume the operations at this step.

  Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await factoryRegistry
      .connect(governanceSigner)
      .registerProductFactory.populateTransaction(formattedProductId, rclFactoryAddress)
    console.log('\n✔️ Here is the populated transaction for registering the Revolving Credit Line Factory: ', {
      productId,
      rclFactoryAddress,
      governance,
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
      .registerProductFactory(formattedProductId, rclFactoryAddress, { gasLimit: 80000 })
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  const folderName = getHardhatNetworkName()
  console.log(`\n The informations related to these deployments can be found in deployments/${folderName}.`)
}
