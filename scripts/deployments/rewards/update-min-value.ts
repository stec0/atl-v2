import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, confirm, ZAddress, ZNumber } from '../utils'
import { RMActionPayload, runRewardsManagerScript } from './utils'
import { ethers } from 'ethers'

export async function updateMinPositionValueScript(opts: unknown) {
  console.log('\n Starting script for updating the min position value \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      minPositionValue: ZNumber,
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
      updateMinPositionValue(hre, actionPayload, {
        minPositionValue: parsingResult.data.minPositionValue,
      }),
  )

  console.log('\n✅ Successfully ran script for updating the min position value \n')
}

type UpdateMinPositionValue = {
  minPositionValue: number
}
async function updateMinPositionValue(
  hre: HardhatRuntimeEnvironment,
  { factoryRegistry, instanceId, instance, rewardsManager, token, governance, shouldSendTransaction }: RMActionPayload,
  { minPositionValue }: UpdateMinPositionValue,
) {
  const decimals = await token.decimals()
  const symbol = await token.symbol()

  const formattedMinPositionValue = ethers.parseUnits(minPositionValue.toString(), decimals)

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
        New minPositionValue: ${minPositionValue} ${symbol} (${formattedMinPositionValue})

    `)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .updateMinPositionValue.staticCall(formattedMinPositionValue)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the minimum position value will fail.
    
    Please make sure you have configured the proper address to do this transaction or check the validity of the parameters.
    
    Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsManager
      .connect(governanceSigner)
      .updateMinPositionValue.populateTransaction(formattedMinPositionValue)
    console.log('\n✔️ Here is the populated transaction for updating the minimum position value: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      governance,
      minPositionValue: formattedMinPositionValue,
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
    const tx = await rewardsManager.connect(signer).updateMinPositionValue(formattedMinPositionValue)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(
      `\n✔️ Transaction has been included in a mined block. The minimum position value has been updated to ${formattedMinPositionValue} \n`,
    )
  }
}
