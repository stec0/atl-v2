import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  confirm,
  confirmDeployer,
  getHardhatNetworkName,
  getLatestContractVersion,
  registerLatestFactoryRegistry,
  retrieveReleasedContractArtifact,
  verifyContract,
  ZAddress,
} from '../utils'
import hre from 'hardhat'
import { z } from 'zod'
import { FactoryRegistryFactory } from '../../releases-typings'

export async function factoryRegistryDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Factory Registry \n')

  const parsingResult = z
    .object({
      governance: ZAddress.or(z.undefined()),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  let governance = parsingResult.data.governance
  if (!governance) {
    const { governance: defaultGovernance } = await hre.getNamedAccounts()
    if (!defaultGovernance) {
      console.error(
        '❌ Governance account not found nor in options nor in configuration. You can specify the governance using the option `-gov`',
      )
      process.exit(1)
    }
    governance = defaultGovernance
  }

  await deployFactoryRegistry(hre, { governance })

  console.log('\n✅ Successfully ran deployment script of the Factory Registry \n')
}

type DeployFactoryRegistry = {
  governance: string
}
async function deployFactoryRegistry(hre: HardhatRuntimeEnvironment, { governance }: DeployFactoryRegistry) {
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

  const inputsConfirmed = await confirm(`Please review the inputs:

    Governance address: ${governance}

    Do you wish to continue?`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const deployerSigner = await hre.ethers.getSigner(deployer)
  const artifact = await hre.deployments.getArtifact('FactoryRegistry')
  const contractFactory = new hre.ethers.ContractFactory(artifact.abi, artifact.bytecode, deployerSigner)

  await hre.upgrades.validateImplementation(contractFactory, { kind: 'uups' })
  console.log('\n✔️ The implementation has been validated. It is gonna be deployed if not already done. \n')

  const implementationAddress = await hre.upgrades.deployImplementation(contractFactory, { kind: 'uups' })
  console.log(
    `\n✔️ The implementation contract has been retrieved or deployed. The address is ${implementationAddress} \n`,
  )

  const factoryRegistry = await hre.upgrades.deployProxy(contractFactory, [governance], {
    kind: 'uups',
    useDeployedImplementation: true,
  })
  await factoryRegistry.waitForDeployment()

  console.log(`\n✔️ The proxy has been deployed and initialized. The address is ${await factoryRegistry.getAddress()}`)

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Factory Registry Implementation', { address: implementationAddress as string })
  }

  await registerLatestFactoryRegistry({
    proxy: await factoryRegistry.getAddress(),
    implementationAddress: implementationAddress.toString(),
    governance,
  })

  const ozFilename = network.name !== 'unknown' ? network.name : `unknown-${network.chainId}`
  const factoryRegistryFileName = `factory-registry-${getHardhatNetworkName()}`
  console.log(
    `\n The informations related to this deployment can be found at .openzeppelin/${ozFilename}.json and .openzeppelin/${factoryRegistryFileName}.json\n`,
  )
}
