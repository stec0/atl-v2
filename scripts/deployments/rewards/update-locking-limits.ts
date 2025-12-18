import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, dayToSeconds, ZAddress, ZNumber } from '../utils'
import { RMActionPayload, runRewardsManagerScript } from './utils'

export async function updateLockingLimitsScript(opts: unknown) {
  console.log('\n Starting script for updating the locking duration limits \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      minLockingDuration: ZNumber,
      maxLockingDuration: ZNumber,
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
      updateLockingLimits(hre, actionPayload, {
        minLockingDuration: parsingResult.data.minLockingDuration,
        maxLockingDuration: parsingResult.data.maxLockingDuration,
      }),
  )

  console.log('\n✅ Successfully ran script for updating the locking duration limits \n')
}

type UpdateLockingLimits = {
  minLockingDuration: number
  maxLockingDuration: number
}
async function updateLockingLimits(
  hre: HardhatRuntimeEnvironment,
  { factoryRegistry, instanceId, instance, rewardsManager, governance, shouldSendTransaction }: RMActionPayload,
  { minLockingDuration, maxLockingDuration }: UpdateLockingLimits,
) {
  const rewardsManagerAddress = await rewardsManager.getAddress()
  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()

  const formattedMinLockingDuration = dayToSeconds(minLockingDuration)
  const formattedMaxLockingDuration = dayToSeconds(maxLockingDuration)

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
        New minLockingDuration: ${minLockingDuration} days (${formattedMinLockingDuration} seconds)
        New maxLockingDuration: ${maxLockingDuration} days (${formattedMaxLockingDuration} seconds)

    `)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .updateLockingDurationLimits.staticCall(formattedMinLockingDuration, formattedMaxLockingDuration)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the locking duration limits will fail.
    
    Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
    
    Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsManager
      .connect(governanceSigner)
      .updateLockingDurationLimits.populateTransaction(formattedMinLockingDuration, formattedMaxLockingDuration)
    console.log('\n✔️ Here is the populated transaction for updating the locking duration limits: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      governance,
      minLockingDuration: formattedMinLockingDuration,
      maxLockingDuration: formattedMaxLockingDuration,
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
    const tx = await rewardsManager
      .connect(signer)
      .updateLockingDurationLimits(formattedMinLockingDuration, formattedMaxLockingDuration)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(
      `\n✔️ Transaction has been included in a mined block. The locking durations has been updated with ${formattedMinLockingDuration}-${formattedMaxLockingDuration} \n`,
    )
  }
}
