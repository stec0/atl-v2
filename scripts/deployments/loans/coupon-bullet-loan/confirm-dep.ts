import { z } from 'zod'
import hre from 'hardhat'
import { confirmLoan } from '../common/utils'

export async function confirmDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment confirmation script of the Coupon Bullet Loan \n')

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
  await confirmLoan(hre, 'couponBulletLoan', parsingResult.data.instanceId, network)

  console.log('\n✅ Successfully ran confirmation deployment script of the Coupon Bullet Loan \n')
}
