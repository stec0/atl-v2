import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, ZAddress, ZPercentage } from '../../utils'
import { findFirstRewardsModuleDeployment, RMActionPayload, runRewardsManagerScript } from '../utils'
import { ethers } from 'ethers'
import { RateWeightedTermERC20RewardsFactory } from '../../../releases-typings'

export async function updateWeightedTermERC20RewardsMaxRateScript(opts: unknown) {
  console.log('\n Starting script for updating the max rate of a weight rated term ERC20 rewards module \n')

  const parsingResult = z
    .object({
      name: z.string().min(1),
      instanceId: z.string(),
      maxRate: ZPercentage,
      factoryRegistry: ZAddress.or(z.undefined()),
      dev: z.boolean().default(false),
    })
    .safeParse(opts)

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
      updateMaxRate(hre, action, {
        name: parsingResult.data.name,
        maxRate: parsingResult.data.maxRate,
      }),
  )

  console.log('\n✅ Successfully ran script for updating the max rate of a weight rated term ERC20 rewards module \n')
}

type UpdateMaxRate = {
  name: string
  maxRate: number
}
async function updateMaxRate(
  hre: HardhatRuntimeEnvironment,
  {
    instanceId,
    governance,
    factoryRegistry,
    instance,
    shouldSendTransaction,
    token: poolToken,
    deployer,
  }: RMActionPayload,
  { maxRate, name }: UpdateMaxRate,
) {
  const decimals = await poolToken.decimals()

  const formattedMaxRate = ethers.parseUnits(maxRate.toString(), decimals - BigInt(2))
  const moduleName = await findFirstRewardsModuleDeployment(hre, 'RateWeightedTermERC20Rewards', instanceId, name)
  if (!moduleName) {
    console.error(
      `\n❌ Term ERC20 Rewards Module with name ${moduleName} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModuleDeployment = await hre.deployments.getOrNull(moduleName)
  if (!rewardsModuleDeployment) {
    console.error(
      `\n❌ Rate Weighted Term ERC20 Rewards Module with name ${moduleName} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModule = RateWeightedTermERC20RewardsFactory.connect(
    rewardsModuleDeployment.address,
    hre.ethers.provider,
  )

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${await factoryRegistry.getAddress()}
        Governance address: ${governance} (derived from factory registry)
        -----
        Instance:
            ID: ${instanceId}
            Address: ${await instance.getAddress()}
        -----
        Term ERC20 Rewards Module:
            Address: ${await rewardsModule.getAddress()}
            Name: ${name}
        -----
        New max rate: ${maxRate}% per year (${formattedMaxRate.toString()})
`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)
  await rewardsModule
    .connect(governanceSigner)
    .updateMaxRate.staticCall(formattedMaxRate)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the maximum rate will fail.
    
      Please make sure you have configured the proper address to do this transaction.
    
      The governance address is ${governance}.
    
      Once the issue solved, you can re-run this script to resume the operations at this step.
    
      Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsModule
      .connect(governanceSigner)
      .updateMaxRate.populateTransaction(formattedMaxRate)
    console.log('\n✔️ Here is the populated transaction for adding the rewards module: ', {
      instanceId,
      factoryRegistry: await factoryRegistry.getAddress(),
      instance: await instance.getAddress(),
      governance,
      rewardsModule: await rewardsModule.getAddress(),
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
    const tx = await rewardsModule.connect(signer).updateMaxRate(formattedMaxRate)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
