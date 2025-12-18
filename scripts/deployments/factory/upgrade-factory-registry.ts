import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  checkSigner,
  confirm,
  confirmDeployer,
  getHardhatNetworkName,
  getLatestContractVersion,
  ProxyConfiguration,
  registerLatestFactoryRegistry,
  retrieveLatestFactoryRegistry,
  retrieveReleasedContractArtifact,
  verifyContract,
} from '../utils'
import hre from 'hardhat'
import { z } from 'zod'
import { FactoryRegistryFactory } from '../../releases-typings'

export async function factoryRegistryUpgradeScript(opts: unknown) {
  console.log('\n Starting upgrade script of the Factory Registry \n')

  const parsingResult = z
    .object({
      dev: z.boolean().default(false),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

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

  await upgradeFactoryRegistry(hre, {
    latestConfiguration: latestFactoryRegistry,
    shouldSendTransaction: parsingResult.data.dev,
  })

  console.log('\n✅ Successfully ran upgrade script of the Factory Registry \n')
}

type UpgradeFactoryRegistry = {
  latestConfiguration: ProxyConfiguration
  shouldSendTransaction: boolean
}
async function upgradeFactoryRegistry(
  hre: HardhatRuntimeEnvironment,
  { latestConfiguration, shouldSendTransaction }: UpgradeFactoryRegistry,
) {
  const { deployer } = await hre.getNamedAccounts()
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

  const network = await hre.ethers.provider.getNetwork()
  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Upgrade aborted. Exiting. \n')
    process.exit(0)
  }

  const proxyContract = FactoryRegistryFactory.connect(latestConfiguration.proxy, hre.ethers.provider)
  const governance = await proxyContract.owner()
  const governanceSigner = await hre.ethers.getSigner(governance)

  const latestVersion = await getLatestContractVersion('FactoryRegistry')
  if (!latestVersion) {
    console.error('❌ Unable to retrieve latest version of the Factory Registry. Please make sure to have deployed it.')
    process.exit(1)
  }
  const artifact = await retrieveReleasedContractArtifact('FactoryRegistry', latestVersion)
  const contractFactory = new hre.ethers.ContractFactory(artifact.abi, artifact.bytecode)

  const implementationAddress = await hre.upgrades.prepareUpgrade(latestConfiguration.proxy, contractFactory, {
    kind: 'uups',
  })
  if (implementationAddress.toString().toLowerCase() === latestConfiguration.implementation.toLowerCase()) {
    const confirmContinue = await confirm(`No changes detected in FactoryRegistry implementation.
This may be an error on the CLI side, it may happen if transaction data has been generated but without executing them on chain.
Do you want to continue anyway?`)
    if (!confirmContinue) {
      console.warn('\n Upgrade aborted. \n')
      process.exit(0)
    }
  }
  console.log(
    `\n✔️ The new implementation contract has been retrieved or deployed. The address is ${implementationAddress} \n`,
  )

  if (!shouldSendTransaction) {
    const populatedTransaction = await proxyContract
      .connect(governanceSigner)
      .upgradeTo.populateTransaction(implementationAddress.toString())
    console.log('\n Here is the populated transaction for upgrading the Factory Registry implementation: ', {
      proxy: latestConfiguration.proxy,
      newImplementationAddress: implementationAddress.toString(),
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

    await hre.upgrades.upgradeProxy(latestConfiguration.proxy, contractFactory.connect(signer), { kind: 'uups' })
    console.log(`\n✔️ The proxy has been upgraded.\n`)
  }

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Factory Registry Implementation', {
      address: implementationAddress as string,
    })
  }

  await registerLatestFactoryRegistry({
    proxy: await proxyContract.getAddress(),
    implementationAddress: implementationAddress.toString(),
    governance,
  })

  const ozFilename = network.name !== 'unknown' ? network.name : `unknown-${network.chainId}`
  const factoryRegistryFileName = `factory-registry-${ozFilename}`
  console.log(
    `\n The informations related to this upgrade can be found at .openzeppelin/${ozFilename}.json and .openzeppelin/${factoryRegistryFileName}.json\n`,
  )
}
