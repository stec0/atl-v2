import { Command } from 'commander'
import { factoryRegistryDeploymentScript } from './deploy-factory-registry'
import { rclFactoryDeploymentScript } from './register-rcl-factory'
import { bulletLoanFactoryDeploymentScript } from './register-bullet-loan-factory'
import { factoryRegistryUpgradeScript } from './upgrade-factory-registry'
import { couponBulletLoanFactoryDeploymentScript } from './register-coupon-bullet-loan-factory'
import { installmentLoanFactoryDeploymentScript } from './register-installment-loan-factory'

export function makeFactoryCommand() {
  const factoryCmd = new Command('factory')

  factoryCmd.name('factory').description('CLI for managing factory registry and the registered factories')

  factoryCmd
    .command('deploy-registry')
    .option(
      '-gov, --governance <address>',
      'Address of the governance. Override the configured address for governance if any.',
    )
    .description('Deploy a new UUPS proxy and initialize its implementation with a Factory Registry')
    .action(factoryRegistryDeploymentScript)

  factoryCmd
    .command('upgrade-registry')
    .description('Deploy the new implementation of Factory Registry and upgrade the existing UUPS proxy')
    .option('-dev, --dev', 'Send the upgrade transaction instead of logging the transaction data.')
    .action(factoryRegistryUpgradeScript)

  factoryCmd
    .command('register-bullet-factory')
    .option('-id, --productId <id>', 'Product identifier', 'BL')
    .option('--version <version>', 'Version of the RCL Factory to deploy, e.g. v2.1.1, fallback to latest')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description(
      'Deploy the libraries and a Bullet Loan Factory. Register the deployed product factory in the Factory Registry contract.',
    )
    .action(bulletLoanFactoryDeploymentScript)

  factoryCmd
    .command('register-coupon-bullet-factory')
    .option('-id, --productId <id>', 'Product identifier', 'CBL')
    .option('--version <version>', 'Version of the RCL Factory to deploy, e.g. v2.1.1, fallback to latest')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description(
      'Deploy the libraries and a Coupon Bullet Loan Factory. Register the deployed product factory in the Factory Registry contract.',
    )
    .action(couponBulletLoanFactoryDeploymentScript)

  factoryCmd
    .command('register-installment-factory')
    .option('-id, --productId <id>', 'Product identifier', 'IL')
    .option('--version <version>', 'Version of the factory to deploy, e.g. v2.1.1, fallback to latest')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Override the retrieved address in deployment artifacts.',
    )
    .description(
      'Deploy the libraries and an Installment Loan Factory. Register the deployed product factory in the Factory Registry contract.',
    )
    .action(installmentLoanFactoryDeploymentScript)

  factoryCmd
    .command('register-rcl-factory')
    .option('-id, --productId <id>', 'Product identifier', 'RCL')
    .option('--version <version>', 'Version of the factory to deploy, e.g. v2.1.1, fallback to latest')
    .option('-dev, --dev', 'Send the registration transaction instead of logging the transaction data.')
    .option(
      '-facReg, --factoryRegistry <address>',
      'Address of the factory registry. Overrides the default retrieved address in deployment artifacts.',
    )
    .description(
      'Deploy the RCL logic libraries, a RCL Deployer library and a RCL Factory. Register the deployed product factory in the Factory Registry contract.',
    )
    .action(rclFactoryDeploymentScript)

  return factoryCmd
}
