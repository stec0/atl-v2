import { z } from 'zod'
import hre from 'hardhat'
import {
  getHardhatNetworkName,
  retrieveLatestFactoryRegistry,
  ZAddress,
  ZNumber,
  ZPercentage,
  ZToken,
} from '../../utils'
import { deployLoan } from '../common/utils'

export async function deploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Coupon Bullet Loan \n')

  const parsingResult = z
    .object({
      instanceId: z.string(),
      productId: z.string().min(1),
      factoryRegistry: ZAddress.or(z.undefined()),
      // Custodian
      token: ZToken,
      // Fees
      withdrawalFeesPercentage: ZPercentage,
      exitFeesInflectionThreshold: ZPercentage,
      exitFeesMinPercentage: ZPercentage,
      exitFeesInflectionPercentage: ZPercentage,
      exitFeesMaxPercentage: ZPercentage,
      borrowingFeesPercentage: ZPercentage,
      interestFeesPercentage: ZPercentage,
      // Pool rates and amouts parameters
      minRate: ZPercentage,
      maxRate: ZPercentage,
      rateSpacing: ZPercentage,
      targetOriginationAmount: ZNumber,
      lateInterestFeesRate: ZNumber,
      cancellationFeesPercentage: ZPercentage,
      minDepositAmount: ZNumber,
      minOriginationAmount: ZNumber,
      // Pool durations parameters
      loanDuration: ZNumber,
      repaymentPeriodDuration: ZNumber,
      originationPeriodDuation: ZNumber,
      bookBuildingDuration: ZNumber,
      paymentPeriodDuration: ZNumber,
      // ERC721 params
      positionName: z.string().min(1),
      positionSymbol: z.string().min(1),
      // Else
      dev: z.boolean().default(false),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  const network = await hre.ethers.provider.getNetwork()

  let factoryRegistry = parsingResult.data.factoryRegistry
  if (!factoryRegistry) {
    const latestFactoryRegistry = await retrieveLatestFactoryRegistry()
    if (!latestFactoryRegistry) {
      console.error(
        `❌ Unable to retrieve previous deployed factory on hardhat network ${getHardhatNetworkName()} with chain ID ${
          network.chainId
        }.\nPlease make sure to have deployed a factory registry.\nLearn more with \`yarn cli factory deploy-registry -h\``,
      )
      process.exit(1)
    }
    factoryRegistry = latestFactoryRegistry.proxy
  }

  await deployLoan(hre, 'couponBulletLoan', {
    factoryRegistry,
    instanceId: parsingResult.data.instanceId,
    productId: parsingResult.data.productId,
    token: parsingResult.data.token,
    feeConfig: {
      withdrawalFeesPercentage: parsingResult.data.withdrawalFeesPercentage,
      exitFeesInflectionThreshold: parsingResult.data.exitFeesInflectionThreshold,
      exitFeesMinPercentage: parsingResult.data.exitFeesMinPercentage,
      exitFeesInflectionPercentage: parsingResult.data.exitFeesInflectionPercentage,
      exitFeesMaxPercentage: parsingResult.data.exitFeesMaxPercentage,
      borrowingFeesPercentage: parsingResult.data.borrowingFeesPercentage,
      interestFeesPercentage: parsingResult.data.interestFeesPercentage,
    },
    ratesAndAmountsConfig: {
      minRate: parsingResult.data.minRate,
      maxRate: parsingResult.data.maxRate,
      rateSpacing: parsingResult.data.rateSpacing,
      targetOriginationAmount: parsingResult.data.targetOriginationAmount,
      lateInterestFeesRate: parsingResult.data.lateInterestFeesRate,
      cancellationFeesPercentage: parsingResult.data.cancellationFeesPercentage,
      minDepositAmount: parsingResult.data.minDepositAmount,
      minOriginationAmount: parsingResult.data.minOriginationAmount,
    },
    durationsConfig: {
      loanDuration: parsingResult.data.loanDuration,
      repaymentPeriodDuration: parsingResult.data.repaymentPeriodDuration,
      originationPeriodDuation: parsingResult.data.originationPeriodDuation,
      bookBuildingDuration: parsingResult.data.bookBuildingDuration,
      paymentPeriodDuration: parsingResult.data.paymentPeriodDuration,
    },
    positionConfig: {
      name: parsingResult.data.positionName,
      symbol: parsingResult.data.positionSymbol,
    },
    shouldSendTransaction: parsingResult.data.dev,
  })

  console.log('\n✅ Successfully ran deployment script of the Coupon Bullet Loan \n')
}
