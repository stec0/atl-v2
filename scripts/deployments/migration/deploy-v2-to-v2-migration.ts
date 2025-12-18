import hre from 'hardhat'
import { z } from 'zod'
import {
  ZAddress,
  confirm,
  confirmDeployer,
  generateZReleasedContract,
  getHardhatNetworkName,
  retrieveLatestFactoryRegistry,
  retrieveOrDeployReleasedContract,
  verifyContract,
} from '../utils'
import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { FactoryRegistryFactory, PoolCustodianFactory, RevolvingCreditLineFactory } from '../../releases-typings'

export async function deployV2toV2MigrationContractScript(opts: unknown) {
  console.log('\n Starting deployment script of a new V2 to V2 migration contract \n')

  const parsingResult = await z
    .object({
      sourceInstanceId: z.string().min(1),
      destinationInstanceId: z.string().min(1),
      version: generateZReleasedContract('V2Migration'),
      factoryRegistry: ZAddress.or(z.undefined()),
    })
    .safeParseAsync(opts)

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

  await deployMigrationContract(hre, {
    factoryRegistry,
    sourceInstanceId: parsingResult.data.sourceInstanceId,
    version: parsingResult.data.version,
    destinationInstanceId: parsingResult.data.destinationInstanceId,
  })

  console.log('\n✅ Successfully ran deployment script of the V2 to V2 migration contract \n')
}

type DeployMigrationContract = {
  factoryRegistry: string
  sourceInstanceId: string
  version: string
  destinationInstanceId: string
}
async function deployMigrationContract(hre: HardhatRuntimeEnvironment, payload: DeployMigrationContract) {
  const accounts = await hre.getNamedAccounts()

  const network = await hre.ethers.provider.getNetwork()

  const deployer = accounts.deployer
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

  const factoryRegistry = FactoryRegistryFactory.connect(payload.factoryRegistry, hre.ethers.provider)

  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const sourceRclAddress = await factoryRegistry.productInstances(payload.sourceInstanceId)
  if (!sourceRclAddress) {
    console.error(
      `\n❌ Revolving Credit Line with ID ${payload.sourceInstanceId} is not registered. Please, deploy it first. Deployment is aborted.\n`,
    )
    process.exit(1)
  }

  const destinationRclAddress = await factoryRegistry.productInstances(payload.destinationInstanceId)
  if (!destinationRclAddress) {
    console.error(
      `\n❌ Revolving Credit Line with ID ${payload.destinationInstanceId} is not registered. Please, deploy it first. Deployment is aborted.\n`,
    )
    process.exit(1)
  }

  const sourceRcl = RevolvingCreditLineFactory.connect(sourceRclAddress, hre.ethers.provider)
  const destinationRcl = RevolvingCreditLineFactory.connect(destinationRclAddress, hre.ethers.provider)

  try {
    const sourceCustodian = PoolCustodianFactory.connect(await sourceRcl.CUSTODIAN(), hre.ethers.provider)
    const sourceToken = await sourceCustodian.token()
    const destinationCustodian = PoolCustodianFactory.connect(await destinationRcl.CUSTODIAN(), hre.ethers.provider)
    const destinationToken = await destinationCustodian.token()
    if (sourceToken !== destinationToken) {
      console.error(`\n❌ Source and destination RCLs must have the same underlying token. Deployment is aborted.\n`)
      process.exit(1)
    }
  } catch {
    console.error(`\n❌ Error occured during check on the underlying tokens. Deployment is aborted.\n`)
    process.exit(1)
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${await factoryRegistry.getAddress()}
        Source instance ID: ${payload.sourceInstanceId}
        Destination instance ID: ${payload.destinationInstanceId}

        Contract version: ${payload.version}

        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const migrationContractAddress = await retrieveOrDeployReleasedContract(hre, 'V2Migration', payload.version, {
    args: [await sourceRcl.getAddress(), await destinationRcl.getAddress()],
    from: deployer,
    deploymentName: `V2Migration_${payload.version}-${payload.sourceInstanceId}-${payload.destinationInstanceId}`,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'V2Migration', { address: migrationContractAddress })
  }
}
