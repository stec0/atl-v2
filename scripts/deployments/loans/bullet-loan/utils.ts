import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  ActionPayload,
  ContractName,
  InstanceScriptPayload,
  Methods,
  runOperatedInstanceScript,
  RunOperatedInstanceScriptPayload,
} from '../../utils'

export type BulletLoanActionPayload = ActionPayload<'bulletLoan'>

export async function runBorrowerBulletLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'bulletLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<'bulletLoan', TContractName, TMethod>,
) {
  await runOperatedBulletLoanScript(hre, { ...payload, shouldSendTransaction: true }, payload.borrower, scriptPayload)
}

async function runOperatedBulletLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'bulletLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: BulletLoanActionPayload) => Promise<string> | string),
  scriptPayload: RunOperatedInstanceScriptPayload<'bulletLoan', TContractName, TMethod>,
) {
  await runOperatedInstanceScript(hre, 'bulletLoan', payload, operatorAddress, scriptPayload)
}
