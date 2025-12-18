import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZNumber } from '../utils'
import { runGovernanceRCLScript } from './utils'
import { ethers } from 'ethers'

export async function withdrawFeesScript(opts: unknown) {
  console.log('\n Starting script for withdrawing fees from fees controller \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      fees: ZNumber,
      to: ZAddress,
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
      contract: 'fees',
      method: 'withdrawFees',
      args: async (payload) => {
        let formattedFees
        if (parsingResult.data.fees === 0) {
          formattedFees = ethers.MaxUint256
        } else {
          const decimals = await payload.token.decimals()
          formattedFees = ethers.parseUnits(parsingResult.data.fees.toString(), decimals)
        }
        return [parsingResult.data.to, formattedFees, parsingResult.data.to] as [string, ethers.BigNumberish, string]
      },
    },
  )

  console.log('\n✅ Successfully ran script for withdrawing fees from fees controller \n')
}
