import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress } from '../utils'
import { runGovernanceRCLScript } from './utils'

export async function disallowBorrowerScript(opts: unknown) {
  console.log('\n Starting script for disallowing a borrower \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      borrower: ZAddress,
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
        const borrowerRole = await payload.rolesManager.BORROWER_ROLE()
        return [borrowerRole, parsingResult.data.borrower] as [string, string]
      },
    },
  )

  console.log('\n✅ Successfully ran script for disallowing a borrower \n')
}
