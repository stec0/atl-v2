import { Command } from 'commander'
import { deployV2toV2MigrationContractScript } from './deploy-v2-to-v2-migration'
import { deployV1toV2MigrationContractScript } from './deploy-v1-to-v2-migration'

export function makeMigrationCommand() {
  const migrationCmd = new Command('migration')

  migrationCmd.name('migration').description('CLI for deploying migration contract between existing instances')

  migrationCmd
    .command('v1-to-v2')
    .option('-source, --sourcePoolHash <hash>', 'Hash of the V1 pool to migrate')
    .option('-dest, --destinationInstanceId <id>', 'Instance ID of the V2 rcl to which the V1 pool will be migrated')
    .option('-version, --version <version>', 'Version of the migration contract to deploy. Fallback to latest')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a v1 to v2 migration contract')
    .action(deployV1toV2MigrationContractScript)

  migrationCmd
    .command('v2-to-v2')
    .option('-source, --sourceInstanceId <id>', 'Instance ID of the V2 rcl to migrate')
    .option('-dest, --destinationInstanceId <id>', 'Instance ID of the V2 rcl to which the V2 RCL will be migrated')
    .option('-version, --version <version>', 'Version of the migration contract to deploy. Fallback to latest')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description('Deploy a v2 to v2 migration contract')
    .action(deployV2toV2MigrationContractScript)

  return migrationCmd
}
