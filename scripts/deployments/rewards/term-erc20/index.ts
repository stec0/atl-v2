import { Command } from 'commander'
import { addTermERC20RewardsModuleScript } from './add-module'
import { emptyTermERC20RewardsScript } from './empty'
import { updateTermERC20RewardsDistributionRateScript } from './update-distribution-rate'
import { updateTermERC20RewardsMultipliersScript } from './update-multipliers'

export function makeTermERC20RewardsCommand() {
  const termERC20RewardsCmd = new Command('term-erc20')
  termERC20RewardsCmd
    .name('term-erc20')
    .description('CLI for deploying and interacting with Term ERC20 Rewards Modules')

  termERC20RewardsCmd
    .command('add-module')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-n, --name <name>', 'Module name addition, formatted as `<instance ID>-<name>-TermERC20Rewards`')
    .requiredOption('-t, --token <type>', 'Token of the rewards. Choice can be `dai`, `usdc`, `atl-dai`, `atl-usdc`')
    .requiredOption(
      '-d, --distributionRate <rate>',
      'Distribution rate of rewards defined as amount of tokens earned for a lock of a position with value 1 and for 1 year without taking into account multiplier, expressed in rewards token',
    )
    .option('-bm, --baseMultiplier <multiplier>', 'Base multiplier value in RAY', '1')
    .option('-mm, --maxMultiplier <multiplier>', 'Max multiplier value in RAY', '1.2')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Term ERC20 Rewards module and add it to the rewards manager')
    .action(addTermERC20RewardsModuleScript)

  termERC20RewardsCmd
    .command('update-rate')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-n, --name <name>', 'Module name addition, formatted as `<instance ID>-<name>-TermERC20Rewards`')
    .requiredOption(
      '-d, --distributionRate <rate>',
      'Distribution rate of rewards defined as amount of tokens earned for a lock of a position with value 1 and for 1 year without taking into account multiplier, expressed in in rewards token',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the distribution rate')
    .action(updateTermERC20RewardsDistributionRateScript)

  termERC20RewardsCmd
    .command('update-multipliers')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-n, --name <name>', 'Module name addition, formatted as `<instance ID>-<name>-TermERC20Rewards`')
    .option('-bm, --baseMultiplier <multiplier>', 'Base multiplier value in RAY', '1')
    .option('-mm, --maxMultiplier <multiplier>', 'Max multiplier value in RAY', '1.2')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the distribution rate')
    .action(updateTermERC20RewardsMultipliersScript)

  termERC20RewardsCmd
    .command('empty')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-n, --name <name>', 'Module name addition, formatted as `<instance ID>-<name>-TermERC20Rewards`')
    .option('-r, --recipient <address>', 'Account to which the unallocated rewards are sent to. Default to governance.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Empty the module balance')
    .action(emptyTermERC20RewardsScript)

  return termERC20RewardsCmd
}
