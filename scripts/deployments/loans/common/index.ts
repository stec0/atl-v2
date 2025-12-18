import { Command } from 'commander'
import { allowBorrowerScript } from './allow-borrower'
import { borrowScript } from './borrow'
import { cancelLoanScript } from './cancel-loan'
import { enableBookBuildingScript } from './enable-book-building'
import { enableOriginationPhaseScript } from './enable-origination-phase'
import { withdrawRemainingEscrowScript } from './withdraw-remaining-escrow'
import { updateMinDepositAmountScript } from './update-min-deposit'

export function extendLoanCommands(cmd: Command) {
  cmd
    .command('allow-borrower')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Grant the borrower role to an address for a Bullet Loan')
    .action(allowBorrowerScript)

  cmd
    .command('enable-origination-phase')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Enable the origination phase for a Bullet Loan')
    .action(enableOriginationPhaseScript)

  cmd
    .command('cancel')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('-r, --redistributeCancelFees', 'Redistribute the cancel fees to lenders')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Cancel a loan')
    .action(cancelLoanScript)

  cmd
    .command('enable-book-building')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Enable book building phase. Borrower script for development only')
    .action(enableBookBuildingScript)

  cmd
    .command('borrow')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .requiredOption('-a, --amount <amount>', 'Amount to be borrowed in token unit')
    .option('-r, --recipient <address>', 'Recipient address of the loan. Default to the borrower address.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Borrow. Borrower script for development only')
    .action(borrowScript)

  cmd
    .command('withdraw-escrow')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('-b, --borrower <address>', 'Address of the borrower performing the transaction')
    .option(
      '-r, --recipient <address>',
      'Recipient address of the remaining escrowed amount. Default to the borrower address.',
    )
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Withdraw the remaining escrowed amount. Borrower script for development only')
    .action(withdrawRemainingEscrowScript)

  cmd
    .command('update-min-deposit')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .requiredOption('--minDepositAmount <amount>', 'Minimum allowed deposit anount in token unit')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .description('Update the minimum deposit amount')
    .action(updateMinDepositAmountScript)

  return cmd
}
