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

export async function installmentLoanFactoryDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Installment Loan Factory \n')

  const parsingResult = await z
    .object({
      factoryRegistry: ZAddress.or(z.undefined()),
      productId: z.string().min(1),
      version: generateZReleasedContract('InstallmentLoanFactory'),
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

  await deployInstallmentLoanFactory(hre, {
    factoryRegistry,
    productId: parsingResult.data.productId,
    factoryVersion: parsingResult.data.version,
    shouldSendTransaction: parsingResult.data.dev,
  })

  console.log('\n✅ Successfully ran deployment script of the Installment Loan Factory \n')
}

type DeployInstallmentLoanFactory = {
  factoryRegistry: string
  productId: string
  factoryVersion: string
  shouldSendTransaction: boolean
}
async function deployInstallmentLoanFactory(
  hre: HardhatRuntimeEnvironment,
  {
    factoryRegistry: factoryRegistryProxyAddress,
    productId,
    shouldSendTransaction,
    factoryVersion,
  }: DeployInstallmentLoanFactory,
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
  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const governanceSigner = await hre.ethers.getSigner(governance)

  const contractNames = ['LoanLogic', 'FundsTransfer', 'InstallmentLoanDeployer'] as const
  const versions = await deriveFactoryDependenciesVersions(factoryVersion, contractNames)
  if (!versions) {
    console.error(`❌ Unable to find versions for ${contractNames.join(', ')} with version ${factoryVersion}`)
    process.exit(1)
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${factoryRegistryAddress}
        Governance address: ${governance} (derived from factory registry)
        Product identifier: ${productId}

        Contract versions:
          ${Object.entries(versions)
            .map(([name, version]) => `${name}: ${version}`)
            .join('\n          ')}

        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const loanLogicAddress = await retrieveOrDeployReleasedContract(hre, 'LoanLogic', versions.LoanLogic, {
    from: deployer,
  })

  const fundsTransferLibraryAddress = await retrieveOrDeployReleasedContract(
    hre,
    'FundsTransfer',
    versions.FundsTransfer,
    {
      from: deployer,
    },
  )

  const installmentLoanDeployerAddress = await retrieveOrDeployReleasedContract(
    hre,
    'InstallmentLoanDeployer',
    versions.InstallmentLoanDeployer,
    {
      from: deployer,
      libraries: {
        LoanLogic: loanLogicAddress,
        FundsTransfer: fundsTransferLibraryAddress,
      },
    },
  )

  const installmentLoanFactoryAddress = await retrieveOrDeployReleasedContract(
    hre,
    'InstallmentLoanFactory',
    factoryVersion,
    {
      from: deployer,
      args: [factoryRegistryProxyAddress],
      libraries: {
        InstallmentLoanDeployer: installmentLoanDeployerAddress,
      },
    },
  )

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Loan Logic', {
      address: loanLogicAddress,
    })
    await verifyContract(hre, 'Funds Transfer', { address: fundsTransferLibraryAddress })
    await verifyContract(hre, 'Installment Loan Deployer', {
      address: installmentLoanDeployerAddress,
      libraries: { LoanLogic: loanLogicAddress, FundsTransfer: fundsTransferLibraryAddress },
    })
    await verifyContract(hre, 'Installment Loan Factory', {
      address: installmentLoanFactoryAddress,
      constructorArguments: [factoryRegistryProxyAddress],
      libraries: { InstallmentLoanDeployer: installmentLoanDeployerAddress },
    })
  }

  await factoryRegistry
    .connect(governanceSigner)
    .registerProductFactory.staticCall(formattedProductId, installmentLoanFactoryAddress)
    .catch((err: any) => {
      console.error(
        `\n❌ The transaction for registering the newly deployed Installment Loan Factory will fail.
    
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
      .registerProductFactory.populateTransaction(formattedProductId, installmentLoanFactoryAddress)
    console.log('\n✔️ Here is the populated transaction for registering the Installment Loan Factory: ', {
      productId,
      installmentLoanFactoryAddress,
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
      .registerProductFactory(formattedProductId, installmentLoanFactoryAddress, { gasLimit: 100000 })
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  const folderName = getHardhatNetworkName()
  console.log(`\n The informations related to these deployments can be found in deployments/${folderName}.`)
}
