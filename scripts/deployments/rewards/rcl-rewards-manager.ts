import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { z } from 'zod'
import hre from 'hardhat'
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
import { RCLActionPayload, runRCLScript } from '../revolving-credit-line/utils'
import { buildRewardsManagerDeploymentName } from './utils'

export async function revolvingCreditLineRewardsManagerDeploymentScript(opts: unknown) {
  console.log('\n Starting deployment script of the Rewards Manager for a Revolving Credit Line \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      minPositionValue: ZNumber,
      minLockingDuration: ZNumber,
      maxLockingDuration: ZNumber,
      deltaExitLockingDuration: ZNumber,
      stakedPositionName: z.string().min(1),
      stakedPositionSymbol: z.string().min(1),
      version: generateZReleasedContract('RCLRewardsManager'),
      factoryRegistry: ZAddress.or(z.undefined()),
    })
    .safeParseAsync(opts)

  if (!parsingResult.success) {
    console.error(parsingResult.error.toString())
    process.exit(1)
  }

  await runRCLScript(
    hre,
    {
      factoryRegistry: parsingResult.data.factoryRegistry,
      instanceId: parsingResult.data.instanceId,
      shouldSendTransaction: false,
    },
    (hre, payload) =>
      deployRCLRewardsManager(hre, payload, {
        minPositionValue: parsingResult.data.minPositionValue,
        minLockingDuration: parsingResult.data.minLockingDuration,
        maxLockingDuration: parsingResult.data.maxLockingDuration,
        deltaExitLockingDuration: parsingResult.data.deltaExitLockingDuration || 0,
        stakedPositionName: parsingResult.data.stakedPositionName,
        stakedPositionSymbol: parsingResult.data.stakedPositionSymbol,
        version: parsingResult.data.version,
      }),
  )

  console.log('\n✅ Successfully ran deployment script of the Rewards Manager for a Revolving Credit Line \n')
}

type DeployRCLRewardsManager = {
  minPositionValue: number
  minLockingDuration: number
  maxLockingDuration: number
  deltaExitLockingDuration: number
  stakedPositionName: string
  stakedPositionSymbol: string
  version: string
}
async function deployRCLRewardsManager(
  hre: HardhatRuntimeEnvironment,
  {
    shouldSendTransaction,
    network,
    rolesManager,
    deployer,
    factoryRegistry,
    governance,
    instanceId,
    instance,
    token,
  }: RCLActionPayload,
  {
    minPositionValue,
    minLockingDuration,
    maxLockingDuration,
    deltaExitLockingDuration,
    stakedPositionName,
    stakedPositionSymbol,
    version,
  }: DeployRCLRewardsManager,
) {
  const decimals = await token.decimals()
  const symbol = await token.symbol()
  const formattedMinPositionValue = ethers.parseUnits(minPositionValue.toString(), decimals)
  const formattedMinLockingDuration = dayToSeconds(minLockingDuration)
  const formattedMaxLockingDuration = dayToSeconds(maxLockingDuration)
  const formattedDeltaExitLockingDuration = dayToSeconds(deltaExitLockingDuration)

  const factoryRegistryAddress = await factoryRegistry.getAddress()
  const instanceAddress = await instance.getAddress()

  const inputsConfirmed = await confirm(`Please review the inputs:
        Factory Registry: ${factoryRegistryAddress}
        -----
        Rewards Manager:
            Governance: ${governance} (derived from factory registry)
            Revolving Credit Line:
                Identifier: ${instanceId}
                Address: ${instanceAddress}
            MinPositionValue: ${minPositionValue} ${symbol} (${formattedMinPositionValue})
            MinLockingDuration: ${minLockingDuration} days (${formattedMinLockingDuration} seconds)
            MaxLockingDuration: ${maxLockingDuration} days (${formattedMaxLockingDuration} seconds)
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

  const rewardsManagerAddress = await retrieveOrDeployReleasedContract(hre, 'RCLRewardsManager', version, {
    args: [
      instanceAddress,
      formattedMinPositionValue,
      formattedMinLockingDuration,
      formattedMaxLockingDuration,
      formattedDeltaExitLockingDuration,
      stakedPositionName,
      stakedPositionSymbol,
    ],
    from: deployer,
    deploymentName: rewardsManagerName,
  })

  if (network.name !== 'unknown') {
    await verifyContract(hre, 'RCL Rewards Manager', {
      address: rewardsManagerAddress,
      constructorArguments: [
        instanceAddress,
        formattedMinPositionValue,
        formattedMinLockingDuration,
        formattedMaxLockingDuration,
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

  console.log("\n Congratulations! You've successfully deployed the Rewards Manager for a Revolving Credit Line.\n")
  console.log("HOWEVER, YOU'RE NOT DONE YET!")
  console.log('You still need to allow this address as an OPERATOR and as a LENDER !')
  console.log('Good luck!')
}
