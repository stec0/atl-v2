import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, ZAddress } from '../utils'
import { RMActionPayload, runRewardsManagerScript } from './utils'

export async function disableScript(opts: unknown) {
  console.log('\n Starting script for disabling the rewards \n')

  const parsingResult = z
    .object({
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
    (hre, actionPayload) =>
      disabledRewards(hre, actionPayload, {
        recipient: parsingResult.data.recipient,
      }),
  )

  console.log('\n✅ Successfully ran script for disabling the rewards \n')
}

type DisableRewards = {
  recipient?: string
}
async function disabledRewards(
  hre: HardhatRuntimeEnvironment,
  { factoryRegistry, instanceId, instance, rewardsManager, governance, shouldSendTransaction }: RMActionPayload,
  { recipient }: DisableRewards,
) {
  const unallocatedRewardsRecipient = recipient || governance

  const rewardsManagerAddress = await rewardsManager.getAddress()
  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        Governance: ${governance} (derived from factory registry)
        -----
        Instance:
            Identifier: ${instanceId}
            Address: ${instanceAddress}
        -----
        Rewards Manager: ${rewardsManagerAddress}
        -----
        Remaining rewards recipient: ${unallocatedRewardsRecipient}

    `)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .disable.staticCall(unallocatedRewardsRecipient)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for disabling the rewards will fail.
    
    Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
    
    Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsManager
      .connect(governanceSigner)
      .disable.populateTransaction(unallocatedRewardsRecipient)
    console.log('\n✔️ Here is the populated transaction for disabling the rewards: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      governance,
      unallocatedRewardsRecipient,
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
    const tx = await rewardsManager.connect(signer).disable(unallocatedRewardsRecipient)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block. The rewards have been disabled.\n`)
  }
}
