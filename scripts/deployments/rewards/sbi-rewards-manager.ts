import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
import { runLoanScript, LoanActionPayload } from '../loans/common/utils'
import {
  ZAddress,
  ZNumber,
  checkSigner,
  confirm,
  dayToSeconds,
  generateZReleasedContract,
  retrieveOrDeployReleasedContract,
  verifyContract,
} from '../utils'
import { ethers } from 'ethers'
import { buildRewardsManagerDeploymentName } from './utils'

export async function bulletLoanRewardsManagerDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Rewards Manager for a Bullet Loan \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      minPositionValue: ZNumber,
      deltaExitLockingDuration: ZNumber,
      stakedPositionName: z.string().min(1),
      stakedPositionSymbol: z.string().min(1),
      version: generateZReleasedContract('SBIRewardsManager'),
      factoryRegistry: ZAddress.or(z.undefined()),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runLoanScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      shouldSendTransaction: false,
    },
    (hre, payload) =>
      deploySBIRewardsManager(hre, payload, {
        minPositionValue: parsingResult.data.minPositionValue,
        deltaExitLockingDuration: parsingResult.data.deltaExitLockingDuration || 0,
        stakedPositionName: parsingResult.data.stakedPositionName,
        stakedPositionSymbol: parsingResult.data.stakedPositionSymbol,
        version: parsingResult.data.version,
      }),
  )

  console.log('\n✅ Successfully ran deployment script of the Rewards Manager for a Bullet Loan \n')
}

type DeploySBIRewardsManager = {
  minPositionValue: number
  deltaExitLockingDuration: number
  stakedPositionName: string
  stakedPositionSymbol: string
  version: string
}
async function deploySBIRewardsManager(
  hre: HardhatRuntimeEnvironment,
  {
    shouldSendTransaction,
    rolesManager,
    network,
    deployer,
    factoryRegistry,
    governance,
    instanceId,
    instance,
    token,
  }: LoanActionPayload,
  {
    minPositionValue,
    deltaExitLockingDuration,
    stakedPositionName,
    stakedPositionSymbol,
    version,
  }: DeploySBIRewardsManager,
) {
  const decimals = await token.decimals()
  const symbol = await token.symbol()
  const formattedMinPositionValue = ethers.parseUnits(minPositionValue.toString(), decimals)
  const formattedDeltaExitLockingDuration = dayToSeconds(deltaExitLockingDuration)

  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        -----
        Rewards Manager:
            Governance: ${governance} (derived from factory registry)
            Bullet Loan:
                Identifier: ${instanceId}
                Address: ${instanceAddress}
            MinPositionValue: ${minPositionValue} ${symbol} (${formattedMinPositionValue})
            DeltaExitLockingDuration: ${deltaExitLockingDuration} days (${formattedDeltaExitLockingDuration} seconds)
            Staked position:
                ERC721 Name: ${stakedPositionName}
                ERC721 SYMBOL: ${stakedPositionSymbol}
            
            Contract version: ${version}

    `)
  if (!inputsConfirmed) {
    console.warn('\n Script aborted. Exiting. \n')
    process.exit(0)
  }

  const rewardsManagerName = buildRewardsManagerDeploymentName(instanceId, version)
  const rewardsManagerAddress = await retrieveOrDeployReleasedContract(hre, 'SBIRewardsManager', version, {
    args: [
      instanceAddress,
      formattedMinPositionValue,
      formattedDeltaExitLockingDuration,
      stakedPositionName,
      stakedPositionSymbol,
    ],
    from: deployer,
    deploymentName: rewardsManagerName,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'SBI Rewards Manager', {
      address: rewardsManagerAddress,
      constructorArguments: [
        instanceAddress,
        formattedMinPositionValue,
        formattedDeltaExitLockingDuration,
        stakedPositionName,
        stakedPositionSymbol,
      ],
    })
  }

  const governanceSigner = await hre.ethers.getSigner(governance)
  await rolesManager
    .connect(governanceSigner)
    .grantRole.staticCall(await rolesManager.OPERATOR_ROLE(), rewardsManagerAddress)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for allowing the deployed rewards manager as operator will fail.
    
      Please make sure you have configured the proper address to do this transaction.
    
      The governance address is ${governance}.
    
      Once the issue solved, you can re-run this script to resume the operations at this step.
    
      Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })

  if (!shouldSendTransaction) {
    const populatedTransaction = await rolesManager
      .connect(governanceSigner)
      .grantRole.populateTransaction(await rolesManager.OPERATOR_ROLE(), rewardsManagerAddress)
    console.log('\n✔️ Here is the populated transaction for allowing the deployed rewards manager as operator: ', {
      instanceId,
      factoryRegistry: await factoryRegistry.getAddress(),
      instance: await instance.getAddress(),
      governance,
      rewardsManager: rewardsManagerAddress,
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
    const tx = await rolesManager.connect(signer).grantRole(await rolesManager.OPERATOR_ROLE(), rewardsManagerAddress)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  console.log("\n Congratulations! You've successfully deployed the Rewards Manager for a Loan.\n")
  console.log("HOWEVER, YOU'RE NOT DONE YET!")
  console.log('You still need to allow this address as an OPERATOR !')
  console.log('Good luck!')
}
