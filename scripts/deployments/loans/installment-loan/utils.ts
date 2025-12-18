import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  ActionPayload,
  ContractName,
  InstanceScriptPayload,
  Methods,
  runOperatedInstanceScript,
  RunOperatedInstanceScriptPayload,
} from '../../utils'

export type InstallmentLoanActionPayload = ActionPayload<'installmentLoan'>

export async function runBorrowerInstallmentLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'installmentLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<'installmentLoan', TContractName, TMethod>,
) {
  await runOperatedInstallmentLoanScript(
    hre,
    { ...payload, shouldSendTransaction: true },
    payload.borrower,
    scriptPayload,
  )
}

async function runOperatedInstallmentLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'installmentLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: InstallmentLoanActionPayload) => Promise<string> | string),
  scriptPayload: RunOperatedInstanceScriptPayload<'installmentLoan', TContractName, TMethod>,
) {
  await runOperatedInstanceScript(hre, 'installmentLoan', payload, operatorAddress, scriptPayload)
}
