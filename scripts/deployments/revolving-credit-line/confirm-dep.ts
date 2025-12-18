import { z } from 'zod'
import hre from 'hardhat'
import { confirmRevolvingCreditLine } from './utils'

export async function revolvingCreditLineConfirmationDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment confirmation script of the RevolvingCreditLine \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  const network = await hre.ethers.provider.getNetwork()
  await confirmRevolvingCreditLine(hre, parsingResult.data.instanceId, network)

  console.log('\n✅ Successfully ran confirmation deployment script of the Revolving Credit Line\n')
}
