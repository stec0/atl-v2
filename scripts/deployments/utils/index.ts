import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { ethers } from 'ethers'
import * as fs from 'fs/promises'
import prompts from 'prompts'
import { DeployOptions } from 'hardhat-deploy/dist/types'
import { getAvailableVersionEqualOrBelow, retrieveReleasedContractArtifact } from './releases'

export * from './files'
export * from './parsing'
export * from './instance-script'
export * from './releases'

export async function retrieveAdapterConfig(
  hre: HardhatRuntimeEnvironment,
  factoryAddress: string,
): Promise<{ success: true; adapter: string; yieldProvider: string } | { success: false }> {
  const factoryVersion = await findFactoryRelease(hre, factoryAddress)
  if (!factoryVersion) return { success: false }

  const adapterVersion = await getAvailableVersionEqualOrBelow('NeutralAdapter', factoryVersion)
  if (!adapterVersion) return { success: false }
  const adapter = await hre.deployments.getOrNull(buildDefaultDeploymentName('NeutralAdapter', adapterVersion))
  if (!adapter) return { success: false }
  const address = adapter.address
  return {
    success: true,
    adapter: address,
    yieldProvider: address,
  }
}

export function formatName(name: string, suffix: string) {
  if (!suffix) return name
  return `${name}_${suffix}`
}

export async function confirm(message: string) {
  const { confirm_prompt } = await prompts({
    type: 'confirm',
    name: 'confirm_prompt',
    message,
  })
  return confirm_prompt
}

export async function confirmDeployer(
  hre: HardhatRuntimeEnvironment,
  payload: { deployer: string; network: ethers.Network },
) {
  const balance = await hre.ethers.provider.getBalance(payload.deployer)
  const confirmation = await confirm(`Please review the deployer and network configurations:

    Deployer
        - address: ${payload.deployer}
        - balance: ${ethers.formatEther(balance)} ETH
    Network:
        - Hardhat network: ${getHardhatNetworkName()}
        - chain ID: ${payload.network.chainId}
        - chain name: ${payload.network.name}

    Do you wish to continue?`)

  return confirmation
}

function buildDefaultDeploymentName(contractName: string, version: string) {
  return `${contractName}_${version}`
}

export async function retrieveOrDeployReleasedContract(
  hre: HardhatRuntimeEnvironment,
  contractName: string,
  version: string,
  options: Omit<DeployOptions, 'contract'> & {
    deploymentName?: string
  },
) {
  const artifact = await retrieveReleasedContractArtifact(contractName, version)
  const deploymentName = options.deploymentName || buildDefaultDeploymentName(contractName, version)
  const address = await retrieveOrDeploy(hre, deploymentName, {
    contract: artifact,
    shouldThrowIfExistingButDifferent: true,
    ...options,
  })
  return address
}

export async function retrieveOrDeploy(
  hre: HardhatRuntimeEnvironment,
  deploymentName: string,
  options: DeployOptions & {
    shouldThrowIfExistingButDifferent?: boolean
  },
) {
  const result = await hre.deployments.fetchIfDifferent(deploymentName, options)
  if (!result.differences && result.address) {
    console.log(
      `\n✔️ The deployment ${deploymentName} is known, deployed contract is found at address ${result.address}. Re-using it.\n`,
    )
    return result.address
  }

  if (options.shouldThrowIfExistingButDifferent && result.address) {
    throw new Error(
      `\n❌ The deployment ${deploymentName} exists already. Please choose another name or remove the existing one. Exiting. \n`,
    )
  }

  console.log(`\n This version of the ${deploymentName} has not been deployed. Deploying it. \n`)
  const deploymentResult = await hre.deployments.deploy(deploymentName, options)
  console.log(
    `\n✔️ The deployment ${deploymentName} has been successfully realised, the deployed contract can be found at address ${deploymentResult.address} \n`,
  )
  return deploymentResult.address
}

export async function retrieveOrAskForNewDeploy(
  hre: HardhatRuntimeEnvironment,
  deploymentName: string,
  options: DeployOptions,
) {
  const result = await hre.deployments.fetchIfDifferent(deploymentName, options)
  if (!result.address) {
    console.log(`\n The ${deploymentName} has not been deployed. Deploying it. \n`)
    const deploymentResult = await hre.deployments.deploy(deploymentName, options)
    console.log(
      `\n✔️ The deployment ${deploymentName} has been successfully realised, the deployed contract can be found at address ${deploymentResult.address} \n`,
    )
    return deploymentResult.address
  }

  if (!result.differences) {
    console.log(
      `\n✔️ The deployment ${deploymentName} is known, deployed contract is found at address ${result.address}. Re-using it.\n`,
    )
    return result.address
  }

  const overrideConfirmation =
    await confirm(`\n The deployment ${deploymentName} already exists at address ${result.address} but it seems outdated.
      Do you want to deploy a new version and override the existing one?
      Otherwise, this script will continue with the existing deployment.
`)
  if (overrideConfirmation) {
    console.log(`\n Deploying a new version of ${deploymentName}. \n`)
    const deploymentResult = await hre.deployments.deploy(deploymentName, options)
    console.log(
      `\n✔️ The deployment ${deploymentName} has been successfully realised, the deployed contract can be found at address ${deploymentResult.address} \n`,
    )
    return deploymentResult.address
  }

  console.log(`\n Keeping existing deployment ${deploymentName} at address ${result.address} \n`)
  return result.address
}

export async function checkSigner(hre: HardhatRuntimeEnvironment, account: string) {
  const signer = await hre.ethers.getSigner(account)
  try {
    await signer.signMessage('hello')
    return signer
  } catch {
    return null
  }
}

export async function preScriptHook() {
  const nodeVersion = process.versions.node
  const content = await fs.readFile('.nvmrc', 'utf8')
  const [, expectedNodeVersion] = content.split('v')
  if (nodeVersion.trim() !== expectedNodeVersion.trim()) {
    console.log(`\n❌ Incorrect node version, expected ${expectedNodeVersion.trim()}, got ${nodeVersion}.
Please make \`nvm use\` in order to use the proper node version. \n`)
    process.exit(1)
  }
}

export function dayToSeconds(day: number) {
  return Math.round(day * 24 * 3600)
}

function sleep(n: number) {
  return new Promise((res) => {
    setTimeout(() => {
      res(null)
    }, n * 1000)
  })
}

type VerifyPayload = {
  address: string
  constructorArguments?: unknown[]
  libraries?: Record<string, string>
}
export async function verifyContract(hre: HardhatRuntimeEnvironment, name: string, payload: VerifyPayload) {
  /**
   * NOTE: Disabled while license is not clarified
   * ******************* Start disabling *******************
   */
  console.warn(
    'Verification of contract is disabled for now. Please edit the function `verifyContract` in `scripts/utils/index.ts` if you want to enable it back.',
  )
  return
  // ******************* End disabling *******************
  for (let i = 0; i < 5; i++) {
    try {
      await verifyContractOnce(hre, name, payload)
      return
    } catch (err) {
      const message = (err as any).message as string
      if (message && message.includes('does not have bytecode')) {
        await sleep(2)
        continue
      }

      if (message) {
        console.error(
          `\n⚠️ Verification of ${name} fails. \nIf fail happens because the data is not yet available on the block explorer, feel free to re-trigger the script in a few seconds in order to try to verify again.\n Actual error: `,
          message,
        )
        return
      }
    }
  }
}

async function verifyContractOnce(
  hre: HardhatRuntimeEnvironment,
  name: string,
  { address, constructorArguments, libraries }: VerifyPayload,
) {
  await hre
    .run('verify:verify', {
      address,
      constructorArguments,
      libraries,
      noCompile: true,
    })
    .then(() => console.log(`\n✔️ Successfully verified ${name} contract \n`))
}

export function getHardhatNetworkName() {
  const network = process.env.HARDHAT_NETWORK
  if (!network) throw new Error('Missing HARDHAT_NETWORK env variable')
  return network.toLowerCase()
}

export async function findFactoryRelease(hre: HardhatRuntimeEnvironment, factoryAddress: string) {
  const deployments = await hre.deployments.all()

  for (const deploymentName in deployments) {
    const deployment = deployments[deploymentName]
    if (deployment.address.toLowerCase() === factoryAddress.toLowerCase()) {
      const els = deploymentName.split('_')
      const version = els[els.length - 1]
      return version
    }
  }

  return undefined
}
