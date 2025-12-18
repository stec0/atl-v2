import { Command } from 'commander'
import { allowBorrowerScript } from './allow-borrower'
import { borrowScript } from './borrow'
import { toggleOpenCloseScript } from './toggle-open-close'
import { revolvingCreditLineConfirmationDeploymentScript } from './confirm-dep'
import { revolvingCreditLineDeploymentScript } from './deploy'
import { executeTimelockScript } from './execute-timelock'
import { repayScript } from './repay'
import { startNonStandardProcedureScript } from './start-non-standard-procedure'
import { updateMinDepositAmountScript } from './update-min-deposit'
import { disallowBorrowerScript } from './disallow-borrower'
import { allowLenderScript } from './allow-lender'
import { disallowLenderScript } from './disallow-lender'
import { toggleLenderRestrictionsScript } from './toggle-lender-restrictions'
import { batchAllowLendersScript } from './batch-allow-lenders'
import { batchAllowBorrowersScript } from './batch-allow-borrowers'
import { batchDisallowBorrowersScript } from './batch-disallow-borrowers'
import { batchAllowLenderAllowersScript } from './batch-allow-lender-allowers'
import { allowLenderAllowerScript } from './allow-lender-allower'
import { batchDisallowLendersScript } from './batch-disallow-lenders'
import { disallowLenderAllowerScript } from './disallow-lender-allower'
import { batchDisallowLenderAllowersScript } from './batch-disallow-lender-allowers'
import { updateFeesControllerScript } from './update-fees-controller'
import { updateMaxBorrowableAmountScript } from './update-max-borrowable-amount'
import { allowOperatorScript } from './allow-operator'
import { disallowOperatorScript } from './disallow-operator'
import { updateFreezePeriodScript } from './update-freeze-period'
import { toggleRolloverScript } from './toggle-rollover'
import { toggleEarlyRepayScript } from './toggle-early-repay'
import { pullFeesScript } from './pull-fees'
import { withdrawFeesScript } from './withdraw-fees'
import { toggleExitScript } from './toggle-exit'

import {
  tenderlyVerifyRcl,
  tenderlyVerifyAllNonLibraryContracts,
  tenderlyVerifyFeesController,
  tenderlyVerifyPoolCustodian,
  tenderlyVerifyStandardRolesManager,
  tenderlyVerifySharedLibraries,
  tenderlyVerifyBorrowerLogic,
  tenderlyVerifyLenderLogic,
  tenderlyVerifyFundsTransfer,
  tenderlyVerifyPositionHelpers,
  tenderlyVerifyAccrualsHelpers,
} from './tenderly-verification'

export function makeRCLCommand() {
  const rclCmd = new Command('rcl')

  rclCmd.name('rcl').description('CLI for deploying, interacting and verifying revolving credit line instances')

  rclCmd
    .command('deploy')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .requiredOption(
      '-t, --token <type>',
      'Token of the pool. Choice can be `dai`, `usdc`, `usdt`, `ageur`, `wbtc`, `weth`, `wmatic`, `atl-usdc` and `atl-dai`',
    )
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    // Fees
    .option('--withdrawalFeesPercentage <percentage>', 'Withdraw fees percentage in %', '0')
    .option('--exitFeesInflectionThreshold <percentage>', 'Exit fees inflection threshold in %', '90')
    .option('--exitFeesMinPercentage <percentage>', 'Exit fees minimum percentage in %', '0')
    .option('--exitFeesInflectionPercentage <percentage>', 'Exit fees inflection percentage in %', '0')
    .option('--exitFeesMaxPercentage <percentage>', 'Exit fees maximum percentage in %', '0')
    .option('--borrowingFeesPercentage <percentage>', 'Borrowing fees percentage in %', '0')
    .option('--interestFeesPercentage <percentage>', 'Repayment fees percentage in %', '0')
    // Pool parameters
    .option('--maxBorrowableAmount <amount>', 'Maximum borrowable amount in token unit', '1000000')
    .option('--minRate <rate>', 'Minimum rate in % per year', '2')
    .option('--maxRate <rate>', 'Maximum rate in % per year', '15')
    .option('--rateSpacing <rate>', 'Rate spacing in % per year', '1')
    .option('--loanDuration <duration>', 'Duration of the loan in days', '30')
    .option('--repaymentPeriodDuration <duration>', 'Duration of the repayment period in days', '1')
    .option('--lateInterestFeesRate <rate>', 'Late repayment fee rate in % per year', '0')
    .option('--minDepositAmount <amount>', 'Minimum allowed deposit anount in token unit', '1')
    // ERC721 params
    .option('--positionName <name>', 'ERC721 name for positions', 'PositionManager')
    .option('--positionSymbol <symbol>', 'ERC721 symbol for positions', 'ATLP')
    // Else
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('--productId <id>', 'Revolving Credit Line product identifier', 'RCL')
    .description('Deploy a Revolving Credit Line alongside a Pool Custodian.')
    .action(revolvingCreditLineDeploymentScript)

  rclCmd
    .command('confirm')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .description(
      'Confirm the deployment of a Revolving Credit Line and Pool Custodian on Etherscan and in this repository',
    )
    .action(revolvingCreditLineConfirmationDeploymentScript)

  rclCmd
    .command('allow-borrower')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the borrower role to an address for a revolving credit line')
    .action(allowBorrowerScript)

  rclCmd
    .command('batch-allow-borrowers')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrowers <address list>', 'Coma separated list of addresses of the borrowers.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the borrower role to a list of addresses for a revolving credit line')
    .action(batchAllowBorrowersScript)

  rclCmd
    .command('disallow-borrower')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the borrower role to an address for a revolving credit line')
    .action(disallowBorrowerScript)

  rclCmd
    .command('allow-operator')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-o, --operator <address>', 'Address of the operator.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the operator role to an address for a revolving credit line')
    .action(allowOperatorScript)

  rclCmd
    .command('disallow-operator')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-o, --operator <address>', 'Address of the operator to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the operator role to an address for a revolving credit line')
    .action(disallowOperatorScript)

  rclCmd
    .command('batch-disallow-borrowers')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrowers <address list>', 'Coma separated list of addresses of the borrowers to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the borrower role to a list of addresses for a revolving credit line')
    .action(batchDisallowBorrowersScript)

  rclCmd
    .command('toggle-restrictions')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Toggle the lenders restrictions on the RCL')
    .action(toggleLenderRestrictionsScript)

  rclCmd
    .command('allow-lender')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-l, --lender <address>', 'Address of the lender.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the lender role to an address for a revolving credit line')
    .action(allowLenderScript)

  rclCmd
    .command('batch-allow-lenders')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-l, --lenders <address list>', 'Coma separated list of addresses of the lenders.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the lender role to a list of addresses for a revolving credit line')
    .action(batchAllowLendersScript)

  rclCmd
    .command('allow-lender-allower')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-l, --lenderAllower <address>', 'Address of the lender allower.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the lender allower role to an address for a revolving credit line')
    .action(allowLenderAllowerScript)

  rclCmd
    .command('batch-allow-lender-allowers')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-l, --lenderAllowers <address list>', 'Coma separated list of addresses of the lender allowers.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the lender allower role to a list of addresses for a revolving credit line')
    .action(batchAllowLenderAllowersScript)

  rclCmd
    .command('disallow-lender')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --lender <address>', 'Address of the lender to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the lender role to an address for a revolving credit line')
    .action(disallowLenderScript)

  rclCmd
    .command('batch-disallow-lenders')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-l, --lenders <address list>', 'Coma separated list of addresses of the lenders to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the lender role for a list of addresses for a revolving credit line')
    .action(batchDisallowLendersScript)

  rclCmd
    .command('disallow-lender-allower')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --lenderAllower <address>', 'Address of the lender to revoke.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the lender allower role to an address for a revolving credit line')
    .action(disallowLenderAllowerScript)

  rclCmd
    .command('batch-disallow-lender-allowers')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption(
      '-l, --lenderAllowers <address list>',
      'Coma separated list of addresses of the lender allowers to revoke.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Revoke the lender allower role for a list of addresses for a revolving credit line')
    .action(batchDisallowLenderAllowersScript)

  rclCmd
    .command('toggle-open-close')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Toggle the open/close status of the order book')
    .action(toggleOpenCloseScript)

  rclCmd
    .command('borrow')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .requiredOption('-a, --amount <amount>', 'Amount to be borrowed in token unit')
    .option('-r, --recipient <address>', 'Recipient address of the loan. Default to the borrower address.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Borrow. Borrower script for development only')
    .action(borrowScript)

  rclCmd
    .command('repay')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Repay the current loan. Borrower script for development only')
    .action(repayScript)

  rclCmd
    .command('update-min-deposit')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('--minDepositAmount <amount>', 'Minimum allowed deposit anount in token unit')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .description('Update the minimum deposit amount')
    .action(updateMinDepositAmountScript)

  rclCmd
    .command('update-max-borrowable-amount')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-a, --maxBorrowableAmount <amount>', 'Maximum borrowable amount in token unit')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .description('Update the maximum borrowable amount')
    .action(updateMaxBorrowableAmountScript)

  rclCmd
    .command('start-non-standard-procedure')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .requiredOption('-r, --recipient <address>', 'Recipient address for the rescued funds')
    .requiredOption('-d, --delay <duration>', 'Delay duration for the timelock in days')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .description('Start a non standard case mitigation procedure for the pool')
    .action(startNonStandardProcedureScript)

  rclCmd
    .command('execute-timelock')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .description('Execute the setup timelock')
    .action(executeTimelockScript)

  rclCmd
    .command('update-fees-controller')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .requiredOption(
      '-tag, --tag <tag>',
      'Tag of the new fees controller, deployment name will be formatted as <instance ID>_fees_controller_<tag>',
    )
    .option('-version, --version <version>', 'Version of the fees controller to deploy. Fallback to latest')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    // Fees
    .option('--withdrawalFeesPercentage <percentage>', 'Withdraw fees percentage in %', '0')
    .option('--exitFeesInflectionThreshold <percentage>', 'Exit fees inflection threshold in %', '90')
    .option('--exitFeesMinPercentage <percentage>', 'Exit fees minimum percentage in %', '0')
    .option('--exitFeesInflectionPercentage <percentage>', 'Exit fees inflection percentage in %', '0')
    .option('--exitFeesMaxPercentage <percentage>', 'Exit fees maximum percentage in %', '0')
    .option('--borrowingFeesPercentage <percentage>', 'Borrowing fees percentage in %', '0')
    .option('--interestFeesPercentage <percentage>', 'Repayment fees percentage in %', '0')
    // Else
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Retrieve fees, deploy new Fees Controller and update the instance with it.')
    .action(updateFeesControllerScript)

  rclCmd
    .command('update-rollover-period')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .requiredOption('-r, --freezePeriod <period>', 'Rollover period in days')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the freeze period of the instance.')
    .action(updateFreezePeriodScript)

  rclCmd
    .command('toggle-rollover')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Toggle the rollover of the instance.')
    .action(toggleRolloverScript)

  rclCmd
    .command('toggle-early-repay')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Toggle early repayment the instance.')
    .action(toggleEarlyRepayScript)

  rclCmd
    .command('pull-fees')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Pull due fees from the pool contract to the fees controller.')
    .action(pullFeesScript)

  rclCmd
    .command('withdraw-fees')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .requiredOption('-t, --to <address>', 'Fees destination address')
    .requiredOption('-f, --fees <amount>', 'Amount of fees to withdraw in token unit, set to 0 to withdraw all fees.')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Withdraw fees from the fees controller.')
    .action(withdrawFeesScript)

  rclCmd
    .command('verify-all-non-library-contracts')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .description('Verifies all related contracts of the rcl instance id provided on tenderly')
    .action(tenderlyVerifyAllNonLibraryContracts)

  rclCmd
    .command('verify-rcl')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .description('Verifies the rcl contract of the instance id provided on tenderly')
    .action(tenderlyVerifyRcl)

  rclCmd
    .command('verify-fees-controller')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .description('Verifies the fees controller related to the rcl of the instance id provided on tenderly')
    .action(tenderlyVerifyFeesController)

  rclCmd
    .command('verify-pool-custodian')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .description('Verifies the pool custodian related to the rcl of the instance id provided on tenderly')
    .action(tenderlyVerifyPoolCustodian)

  rclCmd
    .command('verify-standard-roles-manager')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line identifier')
    .description('Verifies the RolesManager related to the rcl of the instance id provided on tenderly')
    .action(tenderlyVerifyStandardRolesManager)

  rclCmd
    .command('verify-all-shared-libraries')
    .description('Verifies all shared libraries on tenderly')
    .action(tenderlyVerifySharedLibraries)
  rclCmd
    .command('verify-borrow-logic')
    .description('Verifies the BorrowerLogic library on tenderly')
    .action(tenderlyVerifyBorrowerLogic)

  rclCmd
    .command('verify-lender-logic')
    .description('Verifies the LenderLogic library on tenderly')
    .action(tenderlyVerifyLenderLogic)

  rclCmd
    .command('verify-funds-transfer ')
    .description('Verifies the FundsTransfer on tenderly')
    .action(tenderlyVerifyFundsTransfer)

  rclCmd
    .command('verify-position-Helper')
    .description('Verifies the PositionHelpers library on tenderly')
    .action(tenderlyVerifyPositionHelpers)

  rclCmd
    .command('verify-accrual-helper')
    .description('Verifies the AccrualHelpers library on tenderly')
    .action(tenderlyVerifyAccrualsHelpers)

  rclCmd
    .command('toggle-exit')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Toggle exit on the instance.')
    .action(toggleExitScript)

  return rclCmd
}
