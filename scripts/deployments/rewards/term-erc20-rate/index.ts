import { Command } from 'commander'
import { addRateWeightedTermERC20RewardsModuleScript } from './add-module'
import { emptyRateWeightedTermERC20RewarScript } from './empty'
import { updateRateWeightedTermERC20RewardsDistributionRateScript } from './update-distribution-rate'
import { updateWeightedTermERC20RewardsMaxRateScript } from './update-max-rate'
import { updateRateWeightedTermERC20RewardsMultipliersScript } from './update-multipliers'

export function makeRateWeightedTermERC20RewardsCommand() {
  const rateWeightedTermERC20RewardsCmd = new Command('term-erc20-rate')
  rateWeightedTermERC20RewardsCmd
    .name('term-erc20-rate')
    .description('CLI for deploying and interacting with Rate Weighted Term ERC20 Rewards Modules')

  rateWeightedTermERC20RewardsCmd
    .command('add-module')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-RateWeightedTermERC20Rewards`',
    )
    .requiredOption('-t, --token <type>', 'Token of the rewards. Choice can be `dai`, `usdc`, `atl-dai`, `atl-usdc`')
    .requiredOption(
      '-d, --distributionRate <rate>',
      'Distribution rate of rewards defined as amount of tokens earned for a lock of a position with value 1 and for 1 year without taking into account multiplier, expressed in in rewards token',
    )
    .option('-bm, --baseMultiplier <multiplier>', 'Base multiplier value in RAY', '1')
    .option('-mm, --maxMultiplier <multiplier>', 'Max multiplier value in RAY', '1.2')
    .option('-mr, --maxRate <rate>', 'Max rate for getting higher multiplier in %', '15')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Rate Weighted Term ERC20 Rewards module and add it to the rewards manager')
    .action(addRateWeightedTermERC20RewardsModuleScript)

  rateWeightedTermERC20RewardsCmd
    .command('update-rate')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-RateWeightedTermERC20Rewards`',
    )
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
    .action(updateRateWeightedTermERC20RewardsDistributionRateScript)

  rateWeightedTermERC20RewardsCmd
    .command('update-multipliers')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-RateWeightedTermERC20Rewards`',
    )
    .option('-bm, --baseMultiplier <multiplier>', 'Base multiplier value in RAY', '1')
    .option('-mm, --maxMultiplier <multiplier>', 'Max multiplier value in RAY', '1.2')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the base and max multipliers')
    .action(updateRateWeightedTermERC20RewardsMultipliersScript)

  rateWeightedTermERC20RewardsCmd
    .command('update-max-rate')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-RateWeightedTermERC20Rewards`',
    )
    .option('-r, --maxRate <multiplier>', 'Max rate for getting higher multiplier in % per year', '15')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the maximum rate')
    .action(updateWeightedTermERC20RewardsMaxRateScript)

  rateWeightedTermERC20RewardsCmd
    .command('empty')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-RateWeightedTermERC20Rewards`',
    )
    .option('-r, --recipient <address>', 'Account to which the unallocated rewards are sent to. Default to governance.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Empty the module balance')
    .action(emptyRateWeightedTermERC20RewarScript)

  return rateWeightedTermERC20RewardsCmd
}
