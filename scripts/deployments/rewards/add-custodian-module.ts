import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import {
  checkSigner,
  generateZReleasedContract,
  retrieveOrDeployReleasedContract,
  verifyContract,
  ZAddress,
} from '../utils'
import { RMActionPayload, runRewardsManagerScript } from './utils'

export async function addCustodianRewardsModuleScript(opts: unknown) {
  console.log('\n Starting script for adding a custodian rewards module \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      factoryRegistry: ZAddress.or(z.undefined()),
      version: generateZReleasedContract('CustodianRewards'),
      dev: z.boolean().default(false),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runRewardsManagerScript(
    hre,
    {
      instanceId: parsingResult.data.instanceId,
      factoryRegistry: parsingResult.data.factoryRegistry,
      shouldSendTransaction: parsingResult.data.dev,
    },
    (hre, p) =>
      addCustodianRewardsModule(hre, p, {
        version: parsingResult.data.version,
      }),
  )

  console.log('\n✅ Successfully ran script for adding a custodian rewards module \n')
}

async function addCustodianRewardsModule(
  hre: HardhatRuntimeEnvironment,
  {
    network,
    instanceId,
    governance,
    custodian,
    rewardsManager,
    deployer,
    factoryRegistry,
    instance,
    shouldSendTransaction,
  }: RMActionPayload,
  { version }: { version: string },
) {
  const custodianRewardsModuleName = `${instanceId}-custodianRewardsModule_${version}`

  const rewardsManagerAddress = await rewardsManager.getAddress()
  const custodianAddress = await custodian.getAddress()
  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()

  const custodianRewardsModuleAddress = await retrieveOrDeployReleasedContract(hre, 'CustodianRewards', version, {
    args: [rewardsManagerAddress, custodianAddress],
    from: deployer,
    deploymentName: custodianRewardsModuleName,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'Custodian Rewards Module', {
      address: custodianRewardsModuleAddress,
      constructorArguments: [rewardsManagerAddress, custodianAddress],
    })
  }

  const governanceSigner = await hre.ethers.getSigner(governance)

  await rewardsManager
    .connect(governanceSigner)
    .addModule.staticCall(custodianRewardsModuleAddress, true)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for adding the module to the Rewards Manager will fail.
    
      Please make sure you have configured the proper address to do this transaction.
    
      The governance address is ${governance}.
    
      Once the issue solved, you can re-run this script to resume the operations at this step.
    
      Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rewardsManager
      .connect(governanceSigner)
      .addModule.populateTransaction(custodianRewardsModuleAddress, true)
    console.log('\n✔️ Here is the populated transaction for adding the Custodian Rewards module: ', {
      instanceId,
      factoryRegistry: factoryRegistryAddress,
      instance: instanceAddress,
      custodian: custodianAddress,
      governance,
      populatedTransaction,
    })
  } else {
    const signer = await checkSigner(hre, governance)
    if (!signer) {
      console.error(
        `\n❌ Unable to perform basic operation with governance signer. Expected address is ${governance}.
      Please make sure you have configured the proper address to do this transaction.
      `,
      )
      process.exit(1)
    }
    const tx = await rewardsManager.connect(signer).addModule(custodianRewardsModuleAddress, true)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }
}
