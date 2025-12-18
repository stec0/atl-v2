import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress } from '../../utils'
import { runGovernanceLoanScript } from './utils'

export async function allowBorrowerScript(opts: unknown) {
  console.log('\n Starting script for allowing a borrower \n')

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

  await runGovernanceLoanScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      shouldSendTransaction: parsingResult.data.dev,
    },
    {
      contract: 'rolesManager',
      method: 'grantRole',
      args: async (payload) => {
        const borrowerRole = await payload.rolesManager.BORROWER_ROLE()
        return [borrowerRole, parsingResult.data.borrower] as [string, string]
      },
    },
  )

  console.log('\n✅ Successfully ran script for allowing a borrower \n')
}
