import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import {
  AllowedToken,
  checkSigner,
  confirm,
  generateZReleasedContract,
  getHardhatNetworkName,
  retrieveOrDeployReleasedContract,
  verifyContract,
  ZAddress,
  ZNumber,
  ZToken,
} from '../../utils'
import { buildRewardsModuleDeploymentName, RMActionPayload, runRewardsManagerScript } from '../utils'
import { ethers } from 'ethers'
import { ERC20Factory } from '../../../releases-typings'

export async function addContinuousERC20RewardsModuleScript(opts: unknown) {
  console.log('\n Starting script for adding a continuous ERC20 rewards module \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      distributedAmountPerYear: ZNumber,
      factoryRegistry: ZAddress.or(z.undefined()),
      token: ZToken,
      name: z.string().min(1),
      version: generateZReleasedContract('ContinuousERC20Rewards'),
      dev: z.boolean().default(false),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runRewardsManagerScript(
    hre,
    {
      instanceId: parsingResult.data.instanceId,
      factoryRegistry: parsingResult.data.factoryRegistry,
      shouldSendTransaction: parsingResult.data.dev,
    },
    (hre, action) =>
      addContinuousERC20RewardsModule(hre, action, {
        name: parsingResult.data.name,
        distributedAmountPerYear: parsingResult.data.distributedAmountPerYear,
        token: parsingResult.data.token,
        version: parsingResult.data.version,
      }),
  )

  console.log('\n✅ Successfully ran script for adding a continuous ERC20 rewards module \n')
}

type AddContinuousERC20Rewards = {
  name: string
  distributedAmountPerYear: number
  token: AllowedToken
  version: string
}
async function addContinuousERC20RewardsModule(
  hre: HardhatRuntimeEnvironment,
  {
    network,
    instanceId,
    governance,
    rewardsManager,
    deployer,
    factoryRegistry,
    instance,
    shouldSendTransaction,
  }: RMActionPayload,
  { token, distributedAmountPerYear, name, version }: AddContinuousERC20Rewards,
) {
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

  const erc20 = ERC20Factory.connect(tokenAddress, hre.ethers.provider)
  const symbol = await erc20.symbol()
  const decimals = await erc20.decimals()

  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const rewardsManagerAddress = await rewardsManager.getAddress()
  const poolAddress = await instance.getAddress()

  const formattedDistributedAmountPerYear = ethers.parseUnits(distributedAmountPerYear.toString(), decimals)

  const moduleName = buildRewardsModuleDeploymentName('ContinuousERC20Rewards', instanceId, name, version)

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        Governance address: ${governance} (derived from factory registry)
        -----
        Instance:
            ID: ${instanceId}
            Address: ${poolAddress}
        -----
        Rewards Manager: ${rewardsManagerAddress}
        -----
        Continuous ERC20 Rewards Module Configuration:
            Full name: ${moduleName}
            Token:
                Symbol: ${symbol}
                Decimals: ${decimals}
                Address: ${tokenAddress}
            Distributed amount of tokens per year: ${distributedAmountPerYear} ${symbol} per year (${formattedDistributedAmountPerYear.toString()})

            Contract Version: ${version}
`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const moduleAddress = await retrieveOrDeployReleasedContract(hre, 'ContinuousERC20Rewards', version, {
    args: [rewardsManagerAddress, tokenAddress, formattedDistributedAmountPerYear],
    from: deployer,
    deploymentName: moduleName,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Continuous ERC20 Rewards Module', {
      address: moduleAddress,
      constructorArguments: [rewardsManagerAddress, tokenAddress, formattedDistributedAmountPerYear],
    })
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .addModule.staticCall(moduleAddress, true)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for adding the module to the Rewards Manager will fail.
    
      Please make sure you have configured the proper address to do this transaction.
    
      The governance address is ${governance}.
    
      Once the issue solved, you can re-run this script to resume the operations at this step.
    
      Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsManager
      .connect(governanceSigner)
      .addModule.populateTransaction(moduleAddress, true)
    console.log('\n✔️ Here is the populated transaction for adding the rewards module: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: poolAddress,
      governance,
      token: tokenAddress,
      distributedAmountPerYear: formattedDistributedAmountPerYear,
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
    const tx = await rewardsManager.connect(signer).addModule(moduleAddress, true)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
