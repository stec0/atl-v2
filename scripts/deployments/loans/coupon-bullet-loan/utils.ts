import { HardhatRuntimeEnvironment } from 'hardhat/types'
import {
  ActionPayload,
  ContractName,
  InstanceScriptPayload,
  Methods,
  runOperatedInstanceScript,
  RunOperatedInstanceScriptPayload,
} from '../../utils'

export type CouponBulletLoanActionPayload = ActionPayload<'couponBulletLoan'>

export async function runBorrowerCouponBulletLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'couponBulletLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: Omit<InstanceScriptPayload, 'shouldSendTransaction'> & { borrower: string },
  scriptPayload: RunOperatedInstanceScriptPayload<'couponBulletLoan', TContractName, TMethod>,
) {
  await runOperatedCouponBulletLoanScript(
    hre,
    { ...payload, shouldSendTransaction: true },
    payload.borrower,
    scriptPayload,
  )
}

async function runOperatedCouponBulletLoanScript<
  TContractName extends ContractName,
  TMethod extends Methods<'couponBulletLoan', TContractName>,
>(
  hre: HardhatRuntimeEnvironment,
  payload: InstanceScriptPayload,
  operatorAddress: string | ((p: CouponBulletLoanActionPayload) => Promise<string> | string),
  scriptPayload: RunOperatedInstanceScriptPayload<'couponBulletLoan', TContractName, TMethod>,
) {
  await runOperatedInstanceScript(hre, 'couponBulletLoan', payload, operatorAddress, scriptPayload)
}
