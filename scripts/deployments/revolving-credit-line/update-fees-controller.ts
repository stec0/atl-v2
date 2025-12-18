import { z } from 'zod'
import hre from 'hardhat'
import { ZAddress, ZPercentage, confirm, generateZReleasedContract, retrieveOrDeployReleasedContract } from '../utils'
import { ConfirmedRevolvingCreditLine, RCLActionPayload, runRCLScript } from './utils'
import { HardhatRuntimeEnvironment } from 'hardhat/types'
import { ethers } from 'ethers'
import { verifyContract } from '../utils'
import { checkSigner, getHardhatNetworkName } from '../utils'
import { PoolTokenFeesControllerFactory } from '../../releases-typings'
import * as fs from 'fs/promises'

export async function updateFeesControllerScript(opts: unknown) {
  console.log('\n Starting script for updating the fees controller \n')

  const parsingResult = await z
    .object({
      instanceId: z.string(),
      tag: z.string().min(1),
      withdrawalFeesPercentage: ZPercentage,
      exitFeesInflectionThreshold: ZPercentage,
      exitFeesMinPercentage: ZPercentage,
      exitFeesInflectionPercentage: ZPercentage,
      exitFeesMaxPercentage: ZPercentage,
      borrowingFeesPercentage: ZPercentage,
      interestFeesPercentage: ZPercentage,
      feesControllerVersion: generateZReleasedContract('PoolTokenFeesController'),
      factoryRegistry: ZAddress.or(z.undefined()),
      dev: z.boolean().default(false),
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
      shouldSendTransaction: parsingResult.data.dev,
    },
    (hre, actionPayload) =>
      deployAndUpdateFeesController(hre, actionPayload, {
        tag: parsingResult.data.tag,
        feesControllerVersion: parsingResult.data.feesControllerVersion,
        feeConfig: {
          withdrawalFeesPercentage: parsingResult.data.withdrawalFeesPercentage,
          exitFeesInflectionThreshold: parsingResult.data.exitFeesInflectionThreshold,
          exitFeesMinPercentage: parsingResult.data.exitFeesMinPercentage,
          exitFeesInflectionPercentage: parsingResult.data.exitFeesInflectionPercentage,
          exitFeesMaxPercentage: parsingResult.data.exitFeesMaxPercentage,
          borrowingFeesPercentage: parsingResult.data.borrowingFeesPercentage,
          interestFeesPercentage: parsingResult.data.interestFeesPercentage,
        },
      }),
  )

  console.log('\n✅ Successfully ran script for updating the fees controller \n')
}

type FeeConfig = {
  withdrawalFeesPercentage: number
  exitFeesInflectionThreshold: number
  exitFeesMinPercentage: number
  exitFeesInflectionPercentage: number
  exitFeesMaxPercentage: number
  borrowingFeesPercentage: number
  interestFeesPercentage: number
}
async function deployAndUpdateFeesController(
  hre: HardhatRuntimeEnvironment,
  actionPayload: RCLActionPayload,
  payload: {
    feesControllerVersion: string
    tag: string
    feeConfig: FeeConfig
  },
) {
  const instanceAddress = await actionPayload.instance.getAddress()

  const decimals = await actionPayload.token.decimals()

  const formattedFeesParameters = {
    withdrawalFeesPercentage: ethers.parseUnits(
      payload.feeConfig.withdrawalFeesPercentage.toString(),
      decimals - BigInt(2),
    ),
    exitFeesInflectionThreshold: ethers.parseUnits(
      payload.feeConfig.exitFeesInflectionThreshold.toString(),
      decimals - BigInt(2),
    ),
    exitFeesMinPercentage: ethers.parseUnits(payload.feeConfig.exitFeesMinPercentage.toString(), decimals - BigInt(2)),
    exitFeesInflectionPercentage: ethers.parseUnits(
      payload.feeConfig.exitFeesInflectionPercentage.toString(),
      decimals - BigInt(2),
    ),
    exitFeesMaxPercentage: ethers.parseUnits(payload.feeConfig.exitFeesMaxPercentage.toString(), decimals - BigInt(2)),
    borrowingFeesPercentage: ethers.parseUnits(
      payload.feeConfig.borrowingFeesPercentage.toString(),
      decimals - BigInt(2),
    ),
    interestFeesPercentage: ethers.parseUnits(
      payload.feeConfig.interestFeesPercentage.toString(),
      decimals - BigInt(2),
    ),
  }

  const deploymentName = `FeesController_${payload.feesControllerVersion}_${actionPayload.instanceId}__${payload.tag}`

  const inputsConfirmed = await confirm(`Please review the inputs:

        Factory Registry: ${await actionPayload.factoryRegistry.getAddress()}
        Governance address: ${actionPayload.governance} (derived from factory registry)
        ------
        Instance identifier: ${actionPayload.instanceId}
        -----
        Fees Controller deployment name: ${deploymentName}
        -----
        Fees:
          Withdrawal fees percentage: ${
            payload.feeConfig.withdrawalFeesPercentage
          }% (${formattedFeesParameters.withdrawalFeesPercentage.toString()})
          Exit fees inflection Threshold: ${
            payload.feeConfig.exitFeesInflectionThreshold
          }% (${formattedFeesParameters.exitFeesInflectionThreshold.toString()})
          Exit fees min percentage: ${
            payload.feeConfig.exitFeesMinPercentage
          }% (${formattedFeesParameters.exitFeesMinPercentage.toString()})
          Exit fees inflection percentage: ${
            payload.feeConfig.exitFeesInflectionPercentage
          }% (${formattedFeesParameters.exitFeesInflectionPercentage.toString()})
          Exit fees max percentage: ${
            payload.feeConfig.exitFeesMaxPercentage
          }% (${formattedFeesParameters.exitFeesMaxPercentage.toString()})
          Borrowing fees percentage: ${
            payload.feeConfig.borrowingFeesPercentage
          }% (${formattedFeesParameters.borrowingFeesPercentage.toString()})
          Repayment fees percentage: ${
            payload.feeConfig.interestFeesPercentage
          }% (${formattedFeesParameters.interestFeesPercentage.toString()})

        Fees Controller version: ${payload.feesControllerVersion}

        Do you wish to continue?`)

  if (!inputsConfirmed) {
    console.warn('\n Deployment aborted. Exiting. \n')
    process.exit(0)
  }

  const existingFeesControllerAddress = await actionPayload.instance.FEES_CONTROLLER()

  const governanceSigner = await hre.ethers.getSigner(actionPayload.governance)

  // 1. Migrate fees from RCL to Fees Controller

  await actionPayload.instance
    .connect(governanceSigner)
    .withdrawFees.staticCall()
    .catch((err) => {
      console.error(
        `\n❌ The transaction for withdrawing fees from the RCL to the existing Fees Controller will fail.
      
        Please make sure you have configured the proper address to do this transaction.
      
        The governance address is ${actionPayload.governance}.
      
        Actual error: `,
        (err as any).message,
      )
      process.exit(1)
    })
  if (!actionPayload.shouldSendTransaction) {
    const populatedTransaction = await actionPayload.instance
      .connect(governanceSigner)
      .withdrawFees.populateTransaction()
    console.log(
      '\n✔️ Here is the populated transaction for withdrawing the fees from the pool to the existing Fees Controller: ',
      {
        instanceId: actionPayload.instanceId,
        factoryRegistry: await actionPayload.factoryRegistry.getAddress(),
        instance: instanceAddress,
        governance: actionPayload.governance,
        existingFeesController: existingFeesControllerAddress,
        populatedTransaction,
      },
    )
  } else {
    const signer = await checkSigner(hre, actionPayload.governance)
    if (!signer) {
      console.error(
        `\n❌ Unable to perform basic operation with governance signer. Expected address is ${actionPayload.governance}.
      Please make sure you have configured the proper address to do this transaction.
      `,
      )
      process.exit(1)
    }
    const tx = await actionPayload.instance.connect(signer).withdrawFees()
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  // 2. Withdraw fees from Fees Controller
  const existingFeesController = await PoolTokenFeesControllerFactory.connect(
    existingFeesControllerAddress,
    hre.ethers.provider,
  )
  await existingFeesController
    .connect(governanceSigner)
    .withdrawFees.staticCall(ethers.ZeroAddress, ethers.MaxUint256, actionPayload.governance)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for withdrawing fees from the existing Fees Controller will fail.
    
        Please make sure you have configured the proper address to do this transaction.
    
        The governance address is ${actionPayload.governance}.

        IMPORTANT: If the error is for insufficient funds, it is expected as the fees have not been migrated from the pool yet.
    
        Actual error: `,
        (err as any).message,
      )
    })
  if (!actionPayload.shouldSendTransaction) {
    const populatedTransaction = await existingFeesController
      .connect(governanceSigner)
      .withdrawFees.populateTransaction(ethers.ZeroAddress, ethers.MaxUint256, actionPayload.governance)
    console.log('\n✔️ Here is the populated transaction for withdrawing the fees from the existing Fees Controller: ', {
      instanceId: actionPayload.instanceId,
      factoryRegistry: await actionPayload.factoryRegistry.getAddress(),
      instance: instanceAddress,
      governance: actionPayload.governance,
      existingFeesController: existingFeesControllerAddress,
      populatedTransaction,
    })
  } else {
    const signer = await checkSigner(hre, actionPayload.governance)
    if (!signer) {
      console.error(
        `\n❌ Unable to perform basic operation with governance signer. Expected address is ${actionPayload.governance}.
          Please make sure you have configured the proper address to do this transaction.
          `,
      )
      process.exit(1)
    }
    const tx = await existingFeesController
      .connect(signer)
      .withdrawFees(ethers.ZeroAddress, ethers.MaxUint256, actionPayload.governance)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  // 3. Deploy new Fees Controller

  const newFeesControllerAddress = await retrieveOrDeployReleasedContract(
    hre,
    'PoolTokenFeesController',
    payload.feesControllerVersion,
    {
      args: [
        await actionPayload.rolesManager.getAddress(),
        formattedFeesParameters.withdrawalFeesPercentage,
        formattedFeesParameters.exitFeesInflectionThreshold,
        formattedFeesParameters.exitFeesMinPercentage,
        formattedFeesParameters.exitFeesInflectionPercentage,
        formattedFeesParameters.exitFeesMaxPercentage,
        formattedFeesParameters.borrowingFeesPercentage,
        formattedFeesParameters.interestFeesPercentage,
      ],
      from: actionPayload.deployer,
      deploymentName,
    },
  )

  if (actionPayload.network.name !== 'unknown') {
    await verifyContract(hre, 'Fees Controller', {
      address: newFeesControllerAddress,
      constructorArguments: [
        await actionPayload.rolesManager.getAddress(),
        formattedFeesParameters.withdrawalFeesPercentage,
        formattedFeesParameters.exitFeesInflectionThreshold,
        formattedFeesParameters.exitFeesMinPercentage,
        formattedFeesParameters.exitFeesInflectionPercentage,
        formattedFeesParameters.exitFeesMaxPercentage,
        formattedFeesParameters.borrowingFeesPercentage,
        formattedFeesParameters.interestFeesPercentage,
      ],
    })
  }

  // 4. Initialize new Fees Controller
  const newFeesController = await PoolTokenFeesControllerFactory.connect(newFeesControllerAddress, hre.ethers.provider)

  const setupPool = await newFeesController.getManagedPool()
  if (setupPool === ethers.ZeroAddress) {
    await newFeesController
      .connect(governanceSigner)
      .initializePool.staticCall(instanceAddress)
      .catch((err) => {
        console.error(
          `\n❌ The transaction for initializing the new Fees Controller will fail.
        
            Please make sure you have configured the proper address to do this transaction.
        
            The governance address is ${actionPayload.governance}.
        
            Actual error: `,
          (err as any).message,
        )
        process.exit(1)
      })
    if (!actionPayload.shouldSendTransaction) {
      const populatedTransaction = await newFeesController
        .connect(governanceSigner)
        .initializePool.populateTransaction(instanceAddress)
      console.log('\n✔️ Here is the populated transaction for initializing the new Fees Controller: ', {
        instanceId: actionPayload.instanceId,
        factoryRegistry: await actionPayload.factoryRegistry.getAddress(),
        instance: instanceAddress,
        governance: actionPayload.governance,
        newFeesController: newFeesControllerAddress,
        populatedTransaction,
      })
    } else {
      const signer = await checkSigner(hre, actionPayload.governance)
      if (!signer) {
        console.error(
          `\n❌ Unable to perform basic operation with governance signer. Expected address is ${actionPayload.governance}.
              Please make sure you have configured the proper address to do this transaction.
              `,
        )
        process.exit(1)
      }
      const tx = await newFeesController.connect(signer).initializePool(instanceAddress)
      console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

      await tx.wait()
      console.log(`\n✔️ Transaction has been included in a mined block.`)
    }
  } else if (setupPool !== instanceAddress) {
    console.error(
      `\n❌ The new Fees Controller is already initialized for another pool.
    
        Please make sure you have configured the proper address to do this transaction.
    
        The governance address is ${actionPayload.governance}.`,
    )
    process.exit(1)
  }

  // 5. Update fees controller in RCL

  await actionPayload.instance
    .connect(governanceSigner)
    .setFeesController.staticCall(newFeesControllerAddress)
    .catch((err) => {
      console.error(
        `\n❌ The transaction for updating the fees controller in the RCL will fail.
        
            Please make sure you have configured the proper address to do this transaction.
        
            The governance address is ${actionPayload.governance}.

            IMPORTANT: If the error is for invalid managed pool, it is expected as the fees controller has not been initialized yet.
        
            Actual error: `,
        (err as any).message,
      )
    })
  if (!actionPayload.shouldSendTransaction) {
    const populatedTransaction = await actionPayload.instance
      .connect(governanceSigner)
      .setFeesController.populateTransaction(newFeesControllerAddress)
    console.log('\n✔️ Here is the populated transaction for updating the fees controller in the RCL: ', {
      instanceId: actionPayload.instanceId,
      factoryRegistry: await actionPayload.factoryRegistry.getAddress(),
      instance: instanceAddress,
      governance: actionPayload.governance,
      newFeesController: newFeesControllerAddress,
      populatedTransaction,
    })
  } else {
    const signer = await checkSigner(hre, actionPayload.governance)
    if (!signer) {
      console.error(
        `\n❌ Unable to perform basic operation with governance signer. Expected address is ${actionPayload.governance}.
            Please make sure you have configured the proper address to do this transaction.
            `,
      )
      process.exit(1)
    }
    const tx = await actionPayload.instance.connect(signer).setFeesController(newFeesControllerAddress)
    console.log(`\n✔️ Transaction has been submitted, its hash is ${tx.hash}`)

    await tx.wait()
    console.log(`\n✔️ Transaction has been included in a mined block.`)
  }

  // 6. Update fees controller address and abi in RCL artifacts

  const addendum = getHardhatNetworkName()
  const path = `deployments/${addendum}/revolving-credit-line/${actionPayload.instanceId}.json`
  const content = await fs.readFile(path, 'utf8')
  const configuration: ConfirmedRevolvingCreditLine = JSON.parse(content)
  const feesControllerArtifact = await hre.artifacts.readArtifact('PoolTokenFeesController')
  const updatedConfiguration: ConfirmedRevolvingCreditLine = {
    ...configuration,
    feesController: {
      address: newFeesControllerAddress,
      abi: feesControllerArtifact.abi,
    },
    confirmedAt: new Date().toISOString(),
  }
  const updatedContent = JSON.stringify(updatedConfiguration, null, 2)
  await fs.writeFile(path, updatedContent)
}
