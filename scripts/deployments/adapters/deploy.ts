import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { confirmDeployer, generateZReleasedContract, retrieveOrDeployReleasedContract, verifyContract } from '../utils'
import hre from 'hardhat'
import { z } from 'zod'

export async function adaptersDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Adapters \n')

  const parsingResult = await z
    .object({
      neutralAdapter: generateZReleasedContract('NeutralAdapter'),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await deployAdapters(hre, parsingResult.data)

  console.log('\n✅ Successfully ran deployment script of the Adapters \n')
}

async function deployAdapters(
  hre: HardhatRuntimeEnvironment,
  versions: {
    neutralAdapter: string
  },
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
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const neutralAdapterAddress = await retrieveOrDeployReleasedContract(hre, 'NeutralAdapter', versions.neutralAdapter, {
    from: deployer,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Neutral Adapter', { address: neutralAdapterAddress })
  }
}
