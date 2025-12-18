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
  ZPercentage,
  ZToken,
} from '../../utils'
import { buildRewardsModuleDeploymentName, RMActionPayload, runRewardsManagerScript } from '../utils'
import { ethers } from 'ethers'
import { ERC20Factory } from '../../../releases-typings'

export async function addRateWeightedTermERC20RewardsModuleScript(opts: unknown) {
  console.log('\n Starting script for adding a rate weighted term ERC20 rewards module \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      distributionRate: ZNumber,
      baseMultiplier: ZNumber,
      maxMultiplier: ZNumber,
      maxRate: ZPercentage,
      factoryRegistry: ZAddress.or(z.undefined()),
      token: ZToken,
      name: z.string().min(1),
      dev: z.boolean().default(false),
      version: generateZReleasedContract('RateWeightedTermERC20Rewards'),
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
      addRateTermERC20RewardsModule(hre, action, {
        name: parsingResult.data.name,
        distributionRate: parsingResult.data.distributionRate,
        baseMultiplier: parsingResult.data.baseMultiplier,
        maxMultiplier: parsingResult.data.maxMultiplier,
        maxRate: parsingResult.data.maxRate,
        token: parsingResult.data.token,
        version: parsingResult.data.version,
      }),
  )

  console.log('\n✅ Successfully ran script for adding a rate weighted term ERC20 rewards module \n')
}

type AddRateTermERC20Rewards = {
  name: string
  distributionRate: number
  baseMultiplier: number
  maxMultiplier: number
  maxRate: number
  token: AllowedToken
  version: string
}
async function addRateTermERC20RewardsModule(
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
    token: poolToken,
  }: RMActionPayload,
  { token, distributionRate, baseMultiplier, maxMultiplier, maxRate, name, version }: AddRateTermERC20Rewards,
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

  const poolTokenDecimals = await poolToken.decimals()
  const erc20 = ERC20Factory.connect(tokenAddress, hre.ethers.provider)

  const symbol = await erc20.symbol()
  const decimals = await erc20.decimals()

  const formattedDistributionRate = ethers.parseUnits(distributionRate.toString(), decimals)
  const formattedBaseMultiplier = ethers.parseUnits(baseMultiplier.toString(), 27)
  const formattedMaxMultiplier = ethers.parseUnits(maxMultiplier.toString(), 27)
  const formattedMaxRate = ethers.parseUnits(maxRate.toString(), poolTokenDecimals - BigInt(2))

  const moduleName = buildRewardsModuleDeploymentName('RateWeightedTermERC20Rewards', instanceId, name, version)

  const maxTokensReceivedForAYear = (formattedDistributionRate * formattedMaxMultiplier) / formattedBaseMultiplier
  const maxApy = ethers.formatUnits(maxTokensReceivedForAYear, decimals - BigInt(2))
  const minTokensReceivedForAYear = formattedDistributionRate
  const minApy = ethers.formatUnits(minTokensReceivedForAYear, decimals - BigInt(2))

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${await factoryRegistry.getAddress()}
        Governance address: ${governance} (derived from factory registry)
        -----
        Instance:
            ID: ${instanceId}
            Address: ${await instance.getAddress()}
        -----
        Rewards Manager: ${await rewardsManager.getAddress()}
        -----
        Term ERC20 Rewards Module Configuration:
            Full name: ${moduleName}
            Token:
                Symbol: ${symbol}
                Decimals: ${decimals}
                Address: ${tokenAddress}
            DistributionRate: ${distributionRate} (${formattedDistributionRate.toString()})
            Base Multiplier: ${baseMultiplier} RAY (${formattedBaseMultiplier.toString()})
            Max Multiplier: ${maxMultiplier} RAY (${formattedMaxMultiplier.toString()})
            Max Rate: ${maxRate}% (${formattedMaxRate.toString()})
            Derived min APY: ${minApy}%
            Derived max APY: ${maxApy}%

            Contract version: ${version}
`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const moduleAddress = await retrieveOrDeployReleasedContract(hre, 'RateWeightedTermERC20Rewards', version, {
    args: [
      await rewardsManager.getAddress(),
      tokenAddress,
      formattedDistributionRate,
      formattedBaseMultiplier,
      formattedMaxMultiplier,
      formattedMaxRate,
    ],
    from: deployer,
    deploymentName: moduleName,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Rate Weighted Term ERC20 Rewards Module', {
      address: moduleAddress,
      constructorArguments: [
        await rewardsManager.getAddress(),
        tokenAddress,
        formattedDistributionRate,
        formattedBaseMultiplier,
        formattedMaxMultiplier,
        formattedMaxRate,
      ],
    })
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .addModule.staticCall(moduleAddress, false)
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
      .addModule.populateTransaction(moduleAddress, false)
    console.log('\n✔️ Here is the populated transaction for adding the rewards module: ', {
      instanceId,
      factoryRegistry: await factoryRegistry.getAddress(),
      instance: await instance.getAddress(),
      governance,
      token: tokenAddress,
      distributionRate: formattedDistributionRate,
      baseMultiplier: formattedBaseMultiplier,
      maxMultiplier: formattedMaxMultiplier,
      maxRate: formattedMaxRate,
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
    const tx = await rewardsManager.connect(signer).addModule(moduleAddress, false)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
