import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, ZAddress, ZNumber } from '../../utils'
import { findFirstRewardsModuleDeployment, RMActionPayload, runRewardsManagerScript } from '../utils'
import { ethers } from 'ethers'
import { ContinuousERC20RewardsFactory, ERC20Factory } from '../../../releases-typings'

export async function updateContinuousERC20RewardsDistributedAmountPerYearScript(opts: unknown) {
  console.log('\n Starting script for updating the distributed amount per year of a continuous ERC20 rewards module \n')

  const parsingResult = z
    .object({
      name: z.string().min(1),
      instanceId: z.string(),
      distributedAmountPerYear: ZNumber,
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
      updateDistributedAmountPerYear(hre, action, {
        name: parsingResult.data.name,
        distributedAmountPerYear: parsingResult.data.distributedAmountPerYear,
      }),
  )

  console.log(
    '\n✅ Successfully ran script for updating the distributed amount per year of a continuous ERC20 rewards module \n',
  )
}

type UpdateDistributionRate = {
  name: string
  distributedAmountPerYear: number
}
async function updateDistributedAmountPerYear(
  hre: HardhatRuntimeEnvironment,
  { instanceId, governance, factoryRegistry, instance, shouldSendTransaction, deployer }: RMActionPayload,
  { distributedAmountPerYear, name }: UpdateDistributionRate,
) {
  const moduleName = await findFirstRewardsModuleDeployment(hre, 'ContinuousERC20Rewards', instanceId, name)
  if (!moduleName) {
    console.error(
      `\n❌ Continuous ERC20 Rewards Module with name ${moduleName} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModuleDeployment = await hre.deployments.getOrNull(moduleName)
  if (!rewardsModuleDeployment) {
    console.error(
      `\n❌ Continuous ERC20 Rewards Module with name ${moduleName} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModule = ContinuousERC20RewardsFactory.connect(rewardsModuleDeployment.address, hre.ethers.provider)

  const rewardsTokenAddress = await rewardsModule.TOKEN()

  const erc20 = ERC20Factory.connect(rewardsTokenAddress, hre.ethers.provider)
  const symbol = await erc20.symbol()
  const decimals = await erc20.decimals()

  const formattedDistributedAmountPerYear = ethers.parseUnits(distributedAmountPerYear.toString(), decimals)

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${await factoryRegistry.getAddress()}
        Governance address: ${governance} (derived from factory registry)
        -----
        Instance:
            ID: ${instanceId}
            Address: ${await instance.getAddress()}
        -----
        Continuous ERC20 Rewards Module:
            Address: ${await rewardsModule.getAddress()}
            Name: ${name}
        -----
        New distributed amount per year: ${distributedAmountPerYear} ${symbol} per year (${formattedDistributedAmountPerYear.toString()})
`)
  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsModule
    .connect(governanceSigner)
    .updateDistributedAmountPerYear.staticCall(formattedDistributedAmountPerYear)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the distribution rate will fail.
    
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
      .updateDistributedAmountPerYear.populateTransaction(formattedDistributedAmountPerYear)
    console.log('\n✔️ Here is the populated transaction for adding the rewards module: ', {
      instanceId,
      factoryRegistry: await factoryRegistry.getAddress(),
      instance: await instance.getAddress(),
      governance,
      rewardsModule: await rewardsModule.getAddress(),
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
    const tx = await rewardsModule.connect(signer).updateDistributedAmountPerYear(formattedDistributedAmountPerYear)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
