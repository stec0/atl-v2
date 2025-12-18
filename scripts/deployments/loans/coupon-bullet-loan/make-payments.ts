import { z } from 'zod'
import hre from 'hardhat'
import { checkSigner, ZAddress } from '../../utils'
import { runBorrowerCouponBulletLoanScript } from './utils'
import { ethers } from 'ethers'

export async function makePaymentsScript(opts: unknown) {
  console.log('\n Starting script for making due payments \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      factoryRegistry: ZAddress.or(z.undefined()),
      borrower: ZAddress,
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  const borrower = parsingResult.data.borrower

  await runBorrowerCouponBulletLoanScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      borrower,
    },
    {
      contract: 'pool',
      method: 'makePaymentsDue',
      args: async (actionPayload) => {
        const signer = await checkSigner(hre, borrower)
        if (!signer) {
          throw new Error(
            `\n❌ Unable to perform basic operation with borrower signer. Expected address is ${borrower}.
              Please make sure you have configured the proper address to do this transaction.
              `,
          )
        }

        const custodianAddress = await actionPayload.custodian.getAddress()

        const allowance = await actionPayload.token.allowance(borrower, custodianAddress)
        if (allowance !== ethers.MaxUint256) {
          const approveTx = await actionPayload.token.connect(signer).approve(custodianAddress, ethers.MaxUint256)
          console.log(`\n✔️ Approve transaction has been submitted, its hash is ${approveTx.hash}`)
          await approveTx.wait()
          console.log(`\n✔️ Approve transaction has been included in a mined block.`)
        }

        return [] as []
      },
    },
  )

  console.log('\n✅ Successfully ran script for making due payments \n')
}
