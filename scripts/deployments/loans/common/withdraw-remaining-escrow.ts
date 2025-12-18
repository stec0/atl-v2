import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress } from '../../utils'
import { runBorrowerLoanScript } from './utils'

export async function withdrawRemainingEscrowScript(opts: unknown) {
  console.log('\n Starting script for withdrawing remaining escrow \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      factoryRegistry: ZAddress.or(z.undefined()),
      borrower: ZAddress,
      recipient: ZAddress.or(z.undefined()),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runBorrowerLoanScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      borrower: parsingResult.data.borrower,
    },
    {
      contract: 'pool',
      method: 'withdrawRemainingEscrow',
      args: [parsingResult.data.recipient || parsingResult.data.borrower],
    },
  )

  console.log('\n✅ Successfully ran script for withdrawing remaining escrow \n')
}
