import hre from 'hardhat'
import { z } from 'zod'
import {
  ZAddress,
  ZHash,
  confirm,
  confirmDeployer,
  generateZReleasedContract,
  getHardhatNetworkName,
  retrieveLatestFactoryRegistry,
  retrieveOrDeployReleasedContract,
  verifyContract,
} from '../utils'
import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  FactoryRegistryFactory,
  IPoolsControllerFactory,
  PoolCustodianFactory,
  RevolvingCreditLineFactory,
} from '../../releases-typings'

export async function deployV1toV2MigrationContractScript(opts: unknown) {
  console.log('\n Starting deployment script of a new V1 to V2 migration contract \n')

  const parsingResult = await z
    .object({
      sourcePoolHash: ZHash,
      destinationInstanceId: z.string().min(1),
      version: generateZReleasedContract('V1Migration'),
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
    sourcePoolHash: parsingResult.data.sourcePoolHash,
    version: parsingResult.data.version,
    destinationInstanceId: parsingResult.data.destinationInstanceId,
  })

  console.log('\n✅ Successfully ran deployment script of the V1 to V2 migration contract \n')
}

type DeployMigrationContract = {
  factoryRegistry: string
  sourcePoolHash: string
  version: string
  destinationInstanceId: string
}
async function deployMigrationContract(hre: HardhatRuntimeEnvironment, payload: DeployMigrationContract) {
  const accounts = await hre.getNamedAccounts()
  const deployer = accounts.deployer
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

  const factoryRegistry = FactoryRegistryFactory.connect(payload.factoryRegistry, hre.ethers.provider)

  const network = await hre.ethers.provider.getNetwork()

  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const poolsControllerAddress = accounts['poolsController']
  if (!poolsControllerAddress) {
    console.error(
      `\n❌ Pools Controller has not been found. Please, check hardhat configuration. Deployment is aborted.\n`,
    )
    process.exit(1)
  }
  const positionManagerAddress = accounts['positionManager']
  if (!positionManagerAddress) {
    console.error(
      `\n❌ Position Manager has not been found. Please, check hardhat configuration. Deployment is aborted.\n`,
    )
    process.exit(1)
  }
  const poolsController = IPoolsControllerFactory.connect(poolsControllerAddress, hre.ethers.provider)

  const destinationRclAddress = await factoryRegistry.productInstances(payload.destinationInstanceId)
  if (!destinationRclAddress) {
    console.error(
      `\n❌ Revolving Credit Line with ID ${payload.destinationInstanceId} is not registered. Please, deploy it first. Deployment is aborted.\n`,
    )
    process.exit(1)
  }

  const destinationRcl = RevolvingCreditLineFactory.connect(destinationRclAddress, hre.ethers.provider)

  try {
    const poolConfiguration = await poolsController.getPoolParameters(payload.sourcePoolHash)
    const sourceToken = poolConfiguration.underlyingToken
    const destinationCustodian = PoolCustodianFactory.connect(await destinationRcl.CUSTODIAN(), hre.ethers.provider)
    const destinationToken = await destinationCustodian.token()
    if (sourceToken !== destinationToken) {
      console.error(`\n❌ Source and destination must have the same underlying token. Deployment is aborted.\n`)
      process.exit(1)
    }
  } catch {
    console.error(`\n❌ Error occured during check on the underlying tokens. Deployment is aborted.\n`)
    process.exit(1)
  }

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${await factoryRegistry.getAddress()}
        V1 Pools controller: ${await poolsController.getAddress()}
        V1 Position manager: ${positionManagerAddress}
        Source pool hash: ${payload.sourcePoolHash}
        Destination instance ID: ${payload.destinationInstanceId}

        Contract version: ${payload.version}

        Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const migrationContractAddress = await retrieveOrDeployReleasedContract(hre, 'V1Migration', payload.version, {
    args: [payload.sourcePoolHash, positionManagerAddress, await destinationRcl.getAddress()],
    from: deployer,
    deploymentName: `V1Migration_${payload.version}-${payload.sourcePoolHash}-${payload.destinationInstanceId}`,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'V1Migration', { address: migrationContractAddress })
  }
}
