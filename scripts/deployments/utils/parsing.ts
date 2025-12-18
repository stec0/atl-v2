import { z, ZodNumber } from 'zod'
import { ethers } from 'ethers'
import { getAvailableVersions, getLatestContractVersion, verifyVersionExistence } from './releases'

export const ZAdapter = z.enum(['neutral', 'aaveV2', 'aaveV3'])
export type AdapterType = z.infer<typeof ZAdapter>

const hexRegExp = /0x[a-fA-F0-9]+$/

export function generateZReleasedContract(contractName: string) {
  return z
    .string()
    .optional()
    .transform(async (val, ctx) => {
      // If the version is provided, we check that it is a valid one
      // If the version is not provided, we use the latest one
      if (val) {
        const doesVersionExist = await verifyVersionExistence(contractName, val)
        if (!doesVersionExist) {
          const availableVersions = await getAvailableVersions(contractName)
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            message: `The version ${val} has not been found. Available versions are: ${availableVersions.semvers.join(
              ', ',
            )} and ${availableVersions.snapshots.join(', ')}.`,
            path: ['neutralAdapter'],
          })
          return z.NEVER
        }
        return val
      }

      const latestVersion = await getLatestContractVersion(contractName)
      if (!latestVersion) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: `No version of ${contractName} has been found.`,
          path: [`${contractName} version`],
        })
        return z.NEVER
      }
      return latestVersion
    })
}

export const ZHash = z.string().length(66).regex(hexRegExp)

export const ZAddress = z
  .string()
  .length(42)
  .transform((val, ctx) => {
    try {
      const checkSumAddress = ethers.getAddress(val)
      if (checkSumAddress.toLowerCase() !== val.toLowerCase()) {
        throw new Error('Invalid address')
      }
      return checkSumAddress
    } catch {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'Invalid address',
      })
      return z.NEVER
    }
  })

export const ZAddresses = z
  .string()
  .min(1)
  .transform((val, ctx) => {
    const addresses = val
      .split(',')
      .map((v) => v.trim())
      .filter(Boolean)
    const parsedAddress: string[] = []
    for (const address of addresses) {
      try {
        const checkSumAddress = ethers.getAddress(address)
        if (checkSumAddress.toLowerCase() !== address.toLowerCase()) {
          throw new Error('Invalid address')
        }
        parsedAddress.push(checkSumAddress)
      } catch {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: 'Invalid address',
        })
        return z.NEVER
      }
    }
    return parsedAddress
  })

ZodNumber
export const ZNumber = z
  .string()
  .min(1)
  .transform((val, ctx) => {
    const n = Number(val)
    if (isNaN(n)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'Invalid number',
      })
      return z.NEVER
    }
    return n
  })

export const ZPercentage = z
  .string()
  .min(1)
  .transform((val, ctx) => {
    const n = Number(val)
    if (isNaN(n)) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'Invalid number',
      })
      return z.NEVER
    }
    if (n > 100) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        message: 'Invalid percentage value',
      })
      return z.NEVER
    }
    return n
  })

export const ZToken = z.enum(['dai', 'atl-dai', 'usdc', 'atl-usdc', 'usdt', 'ageur', 'wbtc', 'weth', 'wmatic'])
export type AllowedToken = z.infer<typeof ZToken>
