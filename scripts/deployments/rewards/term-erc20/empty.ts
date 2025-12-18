import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, ZAddress } from '../../utils'
import { findFirstRewardsModuleDeployment, RMActionPayload, runRewardsManagerScript } from '../utils'
import { TermERC20RewardsFactory } from '../../../releases-typings'

export async function emptyTermERC20RewardsScript(opts: unknown) {
  console.log('\n Starting script for emptying a term ERC20 rewards module \n')

  const parsingResult = z
    .object({
      name: z.string().min(1),
      instanceId: z.string(),
      recipient: ZAddress.or(z.undefined()),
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
      empty(hre, action, {
        name: parsingResult.data.name,
        recipient: parsingResult.data.recipient,
      }),
  )

  console.log('\n✅ Successfully ran script for emptying a term ERC20 rewards module \n')
}

type Empty = {
  name: string
  recipient?: string
}
async function empty(
  hre: HardhatRuntimeEnvironment,
  { instanceId, governance, factoryRegistry, instance, shouldSendTransaction }: RMActionPayload,
  { recipient, name }: Empty,
) {
  const unallocatedRewardsRecipient = recipient || governance

  const moduleName = await findFirstRewardsModuleDeployment(hre, 'TermERC20Rewards', instanceId, name)
  if (!moduleName) {
    console.error(
      `\n❌ Term ERC20 Rewards Module with name ${name} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModuleDeployment = await hre.deployments.getOrNull(moduleName)
  if (!rewardsModuleDeployment) {
    console.error(
      `\n❌ Term ERC20 Rewards Module with name ${moduleName} has not been found in the deployments. Please, deploy it first.\n`,
    )
    process.exit(1)
  }

  const rewardsModule = TermERC20RewardsFactory.connect(rewardsModuleDeployment.address, hre.ethers.provider)

  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()
  const rewardsModuleAddress = await rewardsModule.getAddress()

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        Governance address: ${governance} (derived from factory registry)
        -----
        Instance:
            ID: ${instanceId}
            Address: ${instanceAddress}
        -----
        Term ERC20 Rewards Module:
            Address: ${rewardsModuleAddress}
            Name: ${name}
`)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsModule
    .connect(governanceSigner)
    .empty.staticCall(unallocatedRewardsRecipient)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for emptying will fail.
    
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
      .empty.populateTransaction(unallocatedRewardsRecipient)
    console.log('\n✔️ Here is the populated transaction for emptying the rewards module: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      governance,
      rewardsModule: rewardsModuleAddress,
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
    const tx = await rewardsModule.connect(signer).empty(unallocatedRewardsRecipient)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
