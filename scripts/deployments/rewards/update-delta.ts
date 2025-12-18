import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, dayToSeconds, ZAddress, ZNumber } from '../utils'
import { RMActionPayload, runRewardsManagerScript } from './utils'
import { IRCLRewardsManager } from '../../releases-typings'

export async function updateDeltaScript(opts: unknown) {
  console.log('\n Starting script for updating the delta locking duration \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      deltaOptOutLockingDuration: ZNumber,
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
      updateDelta(hre, actionPayload, {
        deltaOptOutLockingDuration: parsingResult.data.deltaOptOutLockingDuration,
      }),
  )

  console.log('\n✅ Successfully ran script for updating the delta locking duration \n')
}

type UpdateDelta = {
  deltaOptOutLockingDuration: number
}
async function updateDelta(
  hre: HardhatRuntimeEnvironment,
  { factoryRegistry, instanceId, instance, rewardsManager, governance, shouldSendTransaction }: RMActionPayload,
  { deltaOptOutLockingDuration }: UpdateDelta,
) {
  const formattedDeltaExitLockingDuration = dayToSeconds(deltaOptOutLockingDuration)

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
        New deltaOptOutLockingDuration: ${deltaOptOutLockingDuration} days (${formattedDeltaExitLockingDuration} seconds)

    `)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await (rewardsManager as IRCLRewardsManager)
    .connect(governanceSigner)
    .updateDeltaOptOutLockingDuration.staticCall(formattedDeltaExitLockingDuration)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the delta locking duration will fail.
    
    Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
    
    Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await (rewardsManager as IRCLRewardsManager)
      .connect(governanceSigner)
      .updateDeltaOptOutLockingDuration.populateTransaction(formattedDeltaExitLockingDuration)
    console.log('\n✔️ Here is the populated transaction for updating the delta locking duration: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      governance,
      deltaOptOutLockingDuration: formattedDeltaExitLockingDuration,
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
    const tx = await (rewardsManager as IRCLRewardsManager)
      .connect(signer)
      .updateDeltaOptOutLockingDuration(formattedDeltaExitLockingDuration)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(
      `\n✔️ Transaction has been included in a mined block. The delta exit locking duration has been updated to ${formattedDeltaExitLockingDuration} \n`,
    )
  }
}
