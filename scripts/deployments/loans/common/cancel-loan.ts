import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress } from '../../utils'
import { runGovernanceLoanScript } from './utils'

export async function cancelLoanScript(opts: unknown) {
  console.log('\n Starting script for cancelling loan \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      factoryRegistry: ZAddress.or(z.undefined()),
      redistributeCancelFees: z.boolean(),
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
      contract: 'pool',
      method: 'cancelLoan',
      args: [parsingResult.data.redistributeCancelFees],
    },
  )

  console.log('\n✅ Successfully ran script for cancelling loan \n')
}
