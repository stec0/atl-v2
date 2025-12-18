import { z } from 'zod'
import hre from 'hardhat'
import { dayToSeconds, ZAddress, ZNumber } from '../utils'
import { runGovernanceRCLScript } from './utils'

export async function startNonStandardProcedureScript(opts: unknown) {
  console.log('\n Starting script for starting a non standard case mitigation procedure \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      recipient: ZAddress,
      delay: ZNumber,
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
      method: 'startNonStandardProcedure',
      args: async () => {
        const formattedDelay = dayToSeconds(parsingResult.data.delay)
        return [parsingResult.data.recipient, formattedDelay] as [string, number]
      },
    },
  )

  console.log('\n✅ Successfully ran script for starting a rescue procedure \n')
}
