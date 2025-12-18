import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZNumber } from '../utils'
import { runGovernanceRCLScript } from './utils'
import { ethers } from 'ethers'

export async function updateMaxBorrowableAmountScript(opts: unknown) {
  console.log('\n Starting script for updating maximum borrowable amount \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      maxBorrowableAmount: ZNumber,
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
      method: 'setMaxBorrowableAmount',
      args: async (payload) => {
        const decimals = await payload.token.decimals()

        const formattedMaxBorrowableAmount = ethers.parseUnits(
          parsingResult.data.maxBorrowableAmount.toString(),
          decimals,
        )

        return [formattedMaxBorrowableAmount] as [ethers.BigNumberish]
      },
    },
  )

  console.log('\n✅ Successfully ran script for updating the maximum borrowable amount \n')
}
