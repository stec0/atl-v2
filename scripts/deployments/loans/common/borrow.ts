import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZNumber } from '../../utils'
import { runBorrowerLoanScript } from './utils'
import { ethers } from 'ethers'

export async function borrowScript(opts: unknown) {
  console.log('\n Starting script for borrow \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      factoryRegistry: ZAddress.or(z.undefined()),
      borrower: ZAddress,
      recipient: ZAddress.or(z.undefined()),
      amount: ZNumber,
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
      method: 'borrow',
      args: async (actionPayload) => {
        const decimals = await actionPayload.token.decimals()
        const formattedBorrowedAmount = ethers.parseUnits(parsingResult.data.amount.toString(), decimals)
        return [formattedBorrowedAmount, parsingResult.data.borrower] as [ethers.BigNumberish, string]
      },
    },
  )

  console.log('\n✅ Successfully ran script for borrow \n')
}
