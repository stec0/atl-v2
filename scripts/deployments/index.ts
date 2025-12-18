import hre from 'hardhat'
import { Command } from 'commander'
import { preScriptHook } from './utils'
import { makeBulletLoanCommand, makeCouponBulletLoanCommand, makeInstallmentLoanCommand } from './loans'
import { makeRCLCommand } from './revolving-credit-line'
import { makeFactoryCommand } from './factory'
import { makeRewardsCommand } from './rewards'
import { makeMigrationCommand } from './migration'
import { makeAdaptersCommand } from './adapters'

const program = new Command()

program
  .name('cli')
  .description('CLI for interacting with Atlendis contracts')
  .hook('preAction', () => preScriptHook())

program.addCommand(makeFactoryCommand())
program.addCommand(makeAdaptersCommand())
program.addCommand(makeBulletLoanCommand())
program.addCommand(makeCouponBulletLoanCommand())
program.addCommand(makeInstallmentLoanCommand())
program.addCommand(makeRCLCommand())
program.addCommand(makeRewardsCommand())
program.addCommand(makeMigrationCommand())

program.parse()
