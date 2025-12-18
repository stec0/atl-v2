import { Command } from 'commander'
import { repayScript } from './repay'
import { confirmDeploymentScript } from './confirm-dep'
import { deploymentScript } from './deploy'
import { extendLoanCommands } from '../common'
import { makePaymentsScript } from './make-payments'

export function makeCouponBulletLoanCommand() {
  const cblCmd = new Command('coupon-bullet')
  cblCmd.name('coupon-bullet').description('CLI for deploying and interacting with Coupon Bullet Loan instances')

  cblCmd
    .command('deploy')
    .requiredOption('-id, --instanceId <id>', 'Coupon Bullet Loan instance identifier')
    .requiredOption(
      '-t, --token <type>',
      'Token of the pool. Choice can be `dai`, `usdc`, `usdt`, `ageur`, `wbtc`, `weth`, `wmatic`',
    )
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    // Fees
    .option('--withdrawalFeesPercentage <percentage>', 'Withdrawal fees percentage in %', '0')
    .option('--exitFeesInflectionThreshold <percentage>', 'Exit fees inflection threshold in %', '90')
    .option('--exitFeesMinPercentage <percentage>', 'Exit fees minimum percentage in %', '0')
    .option('--exitFeesInflectionPercentage <percentage>', 'Exit fees inflection percentage in %', '0')
    .option('--exitFeesMaxPercentage <percentage>', 'Exit fees maximum percentage in %', '0')
    .option('--borrowingFeesPercentage <percentage>', 'Borrowing fees percentage in %', '0')
    .option('--interestFeesPercentage <percentage>', 'Repayment fees percentage in %', '0')
    // Pool rates and amounts parameters
    .option('--minRate <rate>', 'Minimum rate in % per year', '2')
    .option('--maxRate <rate>', 'Maximum rate in % per year', '15')
    .option('--rateSpacing <rate>', 'Rate spacing in % per year', '1')
    .option('--targetOriginationAmount <amount>', 'Target origination amount in token unit', '1000000')
    .option('--lateInterestFeesRate <rate>', 'Late repayment fees rate in % per year', '0')
    .option('--cancellationFeesPercentage <percentage>', 'Cancellation fees percentage in %', '0')
    .option('--minDepositAmount <amount>', 'Minimum allowed deposit anount in token unit', '1')
    .option('--minOriginationAmount <amount>', 'Minimum origination amount in token unit', '100000')
    // Pool durations parameters
    .option('--loanDuration <duration>', 'Duration of the loan in days', '30')
    .option('--repaymentPeriodDuration <duration>', 'Duration of the repayment period in days', '1')
    .option('--originationPeriodDuation <duration>', 'Duration of the origination period in days', '5')
    .option('--bookBuildingDuration <duration>', 'Duration of the book building phase in days', '10')
    .option('--paymentPeriodDuration <duration>', 'Duration of the payment in days', '1')
    // ERC721 params
    .option('--positionName <name>', 'ERC721 name for positions', 'Atlendis Position')
    .option('--positionSymbol <symbol>', 'ERC721 symbol for positions', 'ATLP')
    // Else
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('--productId <id>', 'Coupon Bullet Loan product identifier', 'BL')
    .description('Deploy a Coupon Bullet Loan alongside a Pool Custodian.')
    .action(deploymentScript)

  cblCmd
    .command('confirm')
    .requiredOption('-id, --instanceId <id>', 'Coupon Bullet Loan instance identifier')
    .description(
      'Confirm the deployment of a Coupon Bullet Loan and Pool Custodian on Etherscan and in this repository',
    )
    .action(confirmDeploymentScript)

  cblCmd
    .command('repay')
    .requiredOption('-id, --instanceId <id>', 'Coupon Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Repay the current loan. Borrower script for development only')
    .action(repayScript)

  cblCmd
    .command('make-payments')
    .requiredOption('-id, --instanceId <id>', 'Coupon Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Makes the due payments. Borrower script for development only')
    .action(makePaymentsScript)

  return extendLoanCommands(cblCmd)
}
