import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZNumber } from '../../utils'
import { runGovernanceLoanScript } from './utils'
import { ethers } from 'ethers'

export async function updateMinDepositAmountScript(opts: unknown) {
  console.log('\n Starting script for updating minimum deposit amount \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      minDepositAmount: ZNumber,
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
      contract: 'pool',
      method: 'updateMinDepositAmount',
      args: async (payload) => {
        const decimals = await payload.token.decimals()

        const formattedMinDepositAmount = ethers.parseUnits(parsingResult.data.minDepositAmount.toString(), decimals)

        return [formattedMinDepositAmount] as [ethers.BigNumberish]
      },
    },
  )

  console.log('\n✅ Successfully ran script for updating the minimum deposit amount \n')
}
