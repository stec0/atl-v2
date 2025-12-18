import { Command } from 'commander'
import { addContinuousERC20RewardsModuleScript } from './add-module'
import { emptyContinuousERC20RewardsScript } from './empty'
import { updateContinuousERC20RewardsDistributedAmountPerYearScript } from './update-distributed-amount-per-year'

export function makeContinuousERC20RewardsCommand() {
  const continuousERC20RewardsCmd = new Command('continuous-erc20')
  continuousERC20RewardsCmd
    .name('continuous-erc20')
    .description('CLI for deploying and interacting with Continuous ERC20 Rewards Modules')

  continuousERC20RewardsCmd
    .command('add-module')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-ContinuousERC20Rewards`',
    )
    .requiredOption('-t, --token <type>', 'Token of the rewards. Choice can be `dai`, `usdc`, `atl-dai`, `atl-usdc`')
    .requiredOption('-d, --distributedAmountPerYear <amount>', 'Distributed amount of tokens per year in rewards token')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Continuous ERC20 Rewards module and add it to the rewards manager')
    .action(addContinuousERC20RewardsModuleScript)

  continuousERC20RewardsCmd
    .command('update-rate')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-ContinuousERC20Rewards`',
    )
    .requiredOption('-d, --distributedAmountPerYear <amount>', 'Distributed amount of tokens per year in rewards token')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the distributed amount per year')
    .action(updateContinuousERC20RewardsDistributedAmountPerYearScript)

  continuousERC20RewardsCmd
    .command('empty')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-n, --name <name>',
      'Module name addition, formatted as `<instance ID>-<name>-ContinuousERC20Rewards`',
    )
    .option('-r, --recipient <address>', 'Account to which the unallocated rewards are sent to. Default to governance.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Empty the module balance')
    .action(emptyContinuousERC20RewardsScript)

  return continuousERC20RewardsCmd
}
