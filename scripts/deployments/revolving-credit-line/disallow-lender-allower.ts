import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress } from '../utils'
import { runGovernanceRCLScript } from './utils'

export async function disallowLenderAllowerScript(opts: unknown) {
  console.log('\n Starting script for disallowing a lender allower \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      lenderAllower: ZAddress,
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
      contract: 'rolesManager',
      method: 'revokeRole',
      args: async (payload) => {
        const lenderRole = await payload.rolesManager.LENDER_ALLOWER_ROLE()
        return [lenderRole, parsingResult.data.lenderAllower] as [string, string]
      },
    },
  )

  console.log('\n✅ Successfully ran script for disallowing a lender allower \n')
}
