import { tenderly } from 'hardhat'
import * as fs from 'fs/promises'
import { z } from 'zod'
import { getHardhatNetworkName } from '../utils'
import { ConfirmedRevolvingCreditLine, PendingRevolvingCreditLine } from './utils'

import hre from 'hardhat'

async function tenderlyVerifyContracts(
  opts: unknown,
  name: 'revolvingCreditLine' | 'feesController' | 'custodian' | 'rolesManager',
  contractName: string,
) {
  const parsingResult = z
    .object({
      instanceId: z.string(),
    })
    .safeParse(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  const networkName = getHardhatNetworkName()
  const path = `deployments/${networkName}/revolving-credit-line/${parsingResult.data.instanceId}.json`
  const content = await fs.readFile(path, 'utf8')
  const configuration: PendingRevolvingCreditLine | ConfirmedRevolvingCreditLine = JSON.parse(content)

  if (configuration.status == 'pending') {
    console.warn(`\n The Revolving Credit Line must be confirmed locally before verifying it on Tenderly.
    Learn more with \` yarn cli rcl confirm -h\`
    Script aborted. Exiting. \n`)
    process.exit(0)
  }

  await tenderly.verify({
    name: contractName,
    address: configuration[name].address,
  })

  console.log(`\n✅ Successfully verified contract ${contractName} on Tenderly \n`)
}

async function tenderlyVerifySharedLibrary(
  libraryName: 'BorrowerLogic' | 'LenderLogic' | 'FundsTransfer' | 'PositionHelpers' | 'AccrualsHelpers',
) {
  const networkName = getHardhatNetworkName()
  const path = `deployments/${networkName}/${libraryName}.json`
  const content = await fs.readFile(path, 'utf8')
  const configuration: { address: string } = JSON.parse(content)

  await tenderly.verify({
    name: libraryName,
    address: configuration.address,
  })

  console.log(`\n✅ Successfully verified contract ${libraryName} on Tenderly \n`)
}

async function updateCompilerConfig() {
  const networkName = getHardhatNetworkName()
  const lenderLogic: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/LenderLogic.json`, 'utf8'),
  )
  const borrowerLogic: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/BorrowerLogic.json`, 'utf8'),
  )
  const positionHelpers: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/PositionHelpers.json`, 'utf8'),
  )
  const fundsTransfer: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/FundsTransfer.json`, 'utf8'),
  )
  const rclValidation: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/RCLValidation.json`, 'utf8'),
  )
  const accrualsHelpers: { address: string } = JSON.parse(
    await fs.readFile(`deployments/${networkName}/AccrualsHelpers.json`, 'utf8'),
  )

  hre.config.solidity.compilers[0].settings.libraries = {
    'src/products/RevolvingCreditLines/libraries/LenderLogic.sol': {
      LenderLogic: lenderLogic.address,
    },
    'src/products/RevolvingCreditLines/libraries/BorrowerLogic.sol': {
      BorrowerLogic: borrowerLogic.address,
    },
    'src/products/RevolvingCreditLines/libraries/PositionHelpers.sol': {
      PositionHelpers: positionHelpers.address,
    },
    'src/libraries/FundsTransfer.sol': {
      FundsTransfer: fundsTransfer.address,
    },
    'src/products/RevolvingCreditLines/libraries/RCLValidation.sol': {
      RCLValidation: rclValidation.address,
    },
    'src/products/RevolvingCreditLines/libraries/AccrualsHelpers.sol': {
      AccrualsHelpers: accrualsHelpers.address,
    },
  }
}

export async function tenderlyVerifyRcl(opts: unknown) {
  await updateCompilerConfig()
  tenderlyVerifyContracts(opts, 'revolvingCreditLine', 'RevolvingCreditLine')
}
export async function tenderlyVerifyFeesController(opts: unknown) {
  await updateCompilerConfig()
  tenderlyVerifyContracts(opts, 'feesController', 'PoolTokenFeesController')
}
export async function tenderlyVerifyPoolCustodian(opts: unknown) {
  await updateCompilerConfig()
  tenderlyVerifyContracts(opts, 'custodian', 'PoolCustodian')
}
export async function tenderlyVerifyStandardRolesManager(opts: unknown) {
  await updateCompilerConfig()
  tenderlyVerifyContracts(opts, 'rolesManager', 'StandardRolesManager')
}
export async function tenderlyVerifyBorrowerLogic() {
  await updateCompilerConfig()
  tenderlyVerifySharedLibrary('BorrowerLogic')
}
export async function tenderlyVerifyLenderLogic() {
  await updateCompilerConfig()
  tenderlyVerifySharedLibrary('LenderLogic')
}
export async function tenderlyVerifyFundsTransfer() {
  await updateCompilerConfig()
  tenderlyVerifySharedLibrary('FundsTransfer')
}
export async function tenderlyVerifyPositionHelpers() {
  await updateCompilerConfig()
  tenderlyVerifySharedLibrary('PositionHelpers')
}
export async function tenderlyVerifyAccrualsHelpers() {
  await updateCompilerConfig()
  tenderlyVerifySharedLibrary('AccrualsHelpers')
}

export async function tenderlyVerifyAllNonLibraryContracts(opts: unknown) {
  await tenderlyVerifyRcl(opts)
  await tenderlyVerifyFeesController(opts)
  await tenderlyVerifyPoolCustodian(opts)
  await tenderlyVerifyStandardRolesManager(opts)
}

export async function tenderlyVerifySharedLibraries() {
  await tenderlyVerifyBorrowerLogic()
  await tenderlyVerifyLenderLogic()
  await tenderlyVerifyFundsTransfer()
  await tenderlyVerifyPositionHelpers()
  await tenderlyVerifyAccrualsHelpers()
}
