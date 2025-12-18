import { Command } from 'commander'
import { adaptersDeploymentScript } from './deploy'

export function makeAdaptersCommand() {
  const adaptersCmd = new Command('adapters')

  adaptersCmd.name('adapters').description('CLI for deploying custodian adapters')

  adaptersCmd
    .command('deploy')
    .option('--neutral-adapter <neutralAdapter>', 'NeutralAdapter version to deploy, e.g. v2.1.1, fallback to latest')
    .description('Deploy all the custodian adapters')
    .action(adaptersDeploymentScript)

  return adaptersCmd
}
