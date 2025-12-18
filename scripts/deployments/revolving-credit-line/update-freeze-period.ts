import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZNumber, dayToSeconds } from '../utils'
import { runGovernanceRCLScript } from './utils'
import { ethers } from 'ethers'

export async function updateFreezePeriodScript(opts: unknown) {
  console.log('\n Starting script for updating the freeze period \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      freezePeriod: ZNumber,
      factoryRegistry: ZAddress.or(z.undefined()),
      dev: z.boolean().default(false),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runGovernanceRCLScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      shouldSendTransaction: parsingResult.data.dev,
    },
    {
      contract: 'pool',
      method: 'setFreezePeriod',
      args: async () => {
        const freezePeriodInSeconds = dayToSeconds(parsingResult.data.freezePeriod)

        return [freezePeriodInSeconds] as [number]
      },
    },
  )

  console.log('\n✅ Successfully ran script for updating the freeze period \n')
}
