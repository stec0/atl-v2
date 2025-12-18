import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZAddresses } from '../utils'
import { runGovernanceRCLScript } from './utils'

export async function batchDisallowBorrowersScript(opts: unknown) {
  console.log('\n Starting script for disallowing multiple borrowers \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      borrowers: ZAddresses,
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
      method: 'batchRevokeRole',
      args: async (payload) => {
        const lenderRole = await payload.rolesManager.BORROWER_ROLE()
        return [lenderRole, parsingResult.data.borrowers] as [string, string[]]
      },
    },
  )

  console.log('\n✅ Successfully ran script for disallowing multiple borrowers \n')
}
