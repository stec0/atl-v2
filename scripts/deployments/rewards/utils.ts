import { ethers } from 'ethers'
import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  type PoolCustodian,
  type ERC20,
  type FactoryRegistry,
  type IPool,
  type IRewardsManager,
  FactoryRegistryFactory,
  ERC20Factory,
  IPoolFactory,
  PoolCustodianFactory,
  IRewardsManagerFactory,
} from '../../releases-typings'
import { confirmDeployer, getHardhatNetworkName, retrieveLatestFactoryRegistry } from '../utils'

type RewardsManagerScriptPayload = {
  factoryRegistry?: string
  instanceId: string
  shouldSendTransaction: boolean
}

export type RMActionPayload = {
  network: ethers.Network
  deployer: string
  factoryRegistry: FactoryRegistry
  rewardsManager: IRewardsManager
  instance: IPool
  custodian: PoolCustodian
  token: ERC20
  governance: string
  instanceId: string
  shouldSendTransaction: boolean
}

export async function runRewardsManagerScript(
  hre: HardhatRuntimeEnvironment,
  payload: RewardsManagerScriptPayload,
  action: (hre: HardhatRuntimeEnvironment, actionPayload: RMActionPayload) => Promise<void>,
) {
  const { deployer } = await hre.getNamedAccounts()
  if (!deployer) {
    console.error('❌ Deployer account not found')
    process.exit(1)
  }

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

  const factoryRegistry = FactoryRegistryFactory.connect(factoryRegistryAddress, hre.ethers.provider)

  const instanceAddress = await factoryRegistry.productInstances(payload.instanceId)
  if (instanceAddress === ethers.ZeroAddress) {
    console.error(`\n❌ Product instance with ID ${payload.instanceId} is not registered. Please, deploy it first.\n`)
    process.exit(1)
  }
  const instance = IPoolFactory.connect(instanceAddress, hre.ethers.provider)

  const generalConfigurationsConfirmed = await confirmDeployer(hre, {
    deployer,
    network,
  })
  if (!generalConfigurationsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const custodianAddress = await instance.CUSTODIAN()
  const custodian = PoolCustodianFactory.connect(custodianAddress, hre.ethers.provider)

  const tokenAddress = await custodian.token()
  const token = ERC20Factory.connect(tokenAddress, hre.ethers.provider)

  const governance = await factoryRegistry.owner()

  const rewardsManagerName = await findFirstRewardsManagerDeployment(hre, payload.instanceId)
  if (!rewardsManagerName) {
    console.error(
      `\n❌ Rewards Manager for product instance with ID ${payload.instanceId} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsManagerDeployment = await hre.deployments.getOrNull(rewardsManagerName)
  if (!rewardsManagerDeployment) {
    console.error(
      `\n❌ Rewards Manager for product instance with ID ${payload.instanceId} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }
  const rewardsManager = IRewardsManagerFactory.connect(rewardsManagerDeployment.address, hre.ethers.provider)

  await action(hre, {
    network,
    deployer,
    factoryRegistry,
    rewardsManager,
    instance,
    custodian,
    token,
    governance,
    shouldSendTransaction: payload.shouldSendTransaction,
    instanceId: payload.instanceId,
  })
}

export function buildRewardsManagerDeploymentName(instanceId: string, version: string) {
  return `${instanceId}-RewardsManager-${version}`
}

/**
 * Find the first RewardsManager deployment for a given instanceId
 * @dev This does not support multiple rewards manager per instance as we take the first one
 */
async function findFirstRewardsManagerDeployment(
  hre: HardhatRuntimeEnvironment,
  instanceId: string,
): Promise<string | undefined> {
  const deployments = await hre.deployments.all()
  return Object.keys(deployments).find((name) => name.startsWith(`${instanceId}-RewardsManager_`))
}

type RewardsModuleType = 'TermERC20Rewards' | 'RateWeightedTermERC20Rewards' | 'ContinuousERC20Rewards'
export function buildRewardsModuleDeploymentName(
  rewardsModuleType: RewardsModuleType,
  instanceId: string,
  addendum: string,
  version: string,
) {
  return `${instanceId}-${addendum}-${rewardsModuleType}_${version}`
}

/**
 * Find the first rewards module deployment for a given instanceId and name
 * @dev This does not support multiple rewards modules per instance with the same name as we take the first one
 */
export async function findFirstRewardsModuleDeployment(
  hre: HardhatRuntimeEnvironment,
  rewardsModuleType: RewardsModuleType,
  instanceId: string,
  name: string,
): Promise<string | undefined> {
  const deployments = await hre.deployments.all()
  return Object.keys(deployments).find((n) => n.startsWith(`${instanceId}-${name}-${rewardsModuleType}_`))
}
