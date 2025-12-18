import { Command } from 'commander'
import { addCustodianRewardsModuleScript } from './add-custodian-module'
import { makeContinuousERC20RewardsCommand } from './continuous-erc20'
import { disableScript } from './disable'
import { revolvingCreditLineRewardsManagerDeploymentScript } from './rcl-rewards-manager'
import { bulletLoanRewardsManagerDeploymentScript } from './sbi-rewards-manager'
import { makeTermERC20RewardsCommand } from './term-erc20'
import { makeRateWeightedTermERC20RewardsCommand } from './term-erc20-rate'
import { updateDeltaScript } from './update-delta'
import { updateLockingLimitsScript } from './update-locking-limits'
import { updateMinPositionValueScript } from './update-min-value'

export function makeRewardsCommand() {
  const rewardsCmd = new Command('rewards')
  rewardsCmd.name('rewards').description('CLI for deploying and interacting with Rewards Manager and rewards modules')

  rewardsCmd
    .command('deploy-sbi-manager')
    .requiredOption('-id, --instanceId <id>', 'Bullet Loan instance identifier')
    .option('--minPositionValue <amount>', 'Minimum position value for staking in token units', '5')
    .option('--deltaExitLockingDuration <duration>', 'Allowed delta for rewards term when signalling exit in days', '0')
    .option('--stakedPositionName <name>', 'ERC721 name for staked positions', 'Staked Atlendis Position')
    .option('--stakedPositionSymbol <symbol>', 'ERC721 symbol for staked positions', 'SATLP')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Rewards Manager for a bullet loan instance')
    .action(bulletLoanRewardsManagerDeploymentScript)

  rewardsCmd
    .command('deploy-rcl-manager')
    .requiredOption('-id, --instanceId <id>', 'Revolving Credit Line instance identifier')
    .option('--minPositionValue <amount>', 'Minimum position value for staking in token units', '5')
    .option('--minLockingDuration <duration>', 'Minimum locking duration in days', '15')
    .option('--maxLockingDuration <duration>', 'Maximum locking duration in days', '60')
    .option('--deltaExitLockingDuration <duration>', 'Allowed delta for rewards term when signalling exit in days', '0')
    .option('--stakedPositionName <name>', 'ERC721 name for staked positions', 'Staked Atlendis Position')
    .option('--stakedPositionSymbol <symbol>', 'ERC721 symbol for staked positions', 'SATLP')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Rewards Manager for a revolving credit line instance')
    .action(revolvingCreditLineRewardsManagerDeploymentScript)

  rewardsCmd
    .command('update-delta')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption(
      '-d, --deltaExitLockingDuration <duration>',
      'Allowed delta for rewards term when signalling exit in days',
    )
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the delta opt out locking duration')
    .action(updateDeltaScript)

  rewardsCmd
    .command('update-locking-limits')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-min, --minLockingDuration <duration>', 'Minimum locking duration in days')
    .requiredOption('-max, --maxLockingDuration <duration>', 'Maximum locking duration in days')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the minimum and maximum locking durations')
    .action(updateLockingLimitsScript)

  rewardsCmd
    .command('update-min-value')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .requiredOption('-min, --minPositionValue <amount>', 'Minimum position value in token units')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Update the minimum position value')
    .action(updateMinPositionValueScript)

  rewardsCmd
    .command('disable')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .option('-r, --recipient <address>', 'Account to which the unallocated rewards are sent to. Default to governance.')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Disable the rewards manager and its modules, send all the unallocated rewards to a recipient address')
    .action(disableScript)

  rewardsCmd
    .command('add-custodian-module')
    .requiredOption('-id, --instanceId <id>', 'Instance identifier')
    .option('-dev, --dev', 'Send the transaction instead of logging the transaction data.')
    .option('-version, --version <version>', 'Version of the contract to deploy. Fallback to the latest release.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a Custodian Rewards module and add it to the rewards manager')
    .action(addCustodianRewardsModuleScript)

  rewardsCmd.addCommand(makeContinuousERC20RewardsCommand())
  rewardsCmd.addCommand(makeTermERC20RewardsCommand())
  rewardsCmd.addCommand(makeRateWeightedTermERC20RewardsCommand())

  return rewardsCmd
}
