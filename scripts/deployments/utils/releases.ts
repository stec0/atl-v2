import path from 'node:path'
import {
  GENERATED_DELTA_BUILD_INFOS_ARTIFACTS_FOLDER,
  GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER,
} from '../../releases/constants'
import { compareSemverVersions } from '../../releases/utils'
import fs from 'fs/promises'

export async function getAvailableVersions(contractName: string): Promise<{
  semvers: string[]
  snapshots: string[]
}> {
  const contractArtifactPath = path.join(GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER, contractName)
  const contractFolderExist = await fs.stat(contractArtifactPath).catch(() => false)
  if (!contractFolderExist) {
    console.warn(`❌ The contract artifacts at ${contractArtifactPath} has not been found. No versions available. \n`)
    return {
      semvers: [],
      snapshots: [],
    }
  }

  const fileNames = await fs.readdir(contractArtifactPath)
  const versions = fileNames.map((fileName) => fileName.replace('.json', ''))

  const semvers = []
  const snapshots = []

  for (const version of versions) {
    if (/^v\d+\.\d+\.\d+$/.test(version)) {
      semvers.push(version)
    } else {
      snapshots.push(version)
    }
  }

  semvers.sort(compareSemverVersions)

  return {
    semvers,
    snapshots,
  }
}

export function verifyVersionExistence(contractName: string, version: string): Promise<boolean> {
  const contractArtifactPath = path.join(GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER, contractName, `${version}.json`)
  return fs
    .stat(contractArtifactPath)
    .then(() => true)
    .catch(() => false)
}

export function getLatestContractVersion(contractName: string): Promise<string | undefined> {
  return getAvailableVersions(contractName).then(({ semvers }) => {
    if (semvers.length === 0) return undefined
    return semvers[semvers.length - 1]
  })
}

export async function getAvailableVersionEqualOrBelow(
  contractName: string,
  version: string,
): Promise<string | undefined> {
  const availableVersions = await getAvailableVersions(contractName)
  if (availableVersions.semvers.length === 0 && availableVersions.snapshots.length === 0) return undefined

  const isSemver = /^v\d+\.\d+\.\d+$/.test(version)
  if (!isSemver) {
    return availableVersions.snapshots.includes(version) ? version : undefined
  }

  // We iterate over the sorted available versions, when we find a version that is above the requested one, we return the previous one
  let contractVersion
  for (const availableVersion of availableVersions.semvers) {
    if (compareSemverVersions(version, availableVersion) === -1) {
      break
    }
    contractVersion = availableVersion
  }

  return contractVersion
}

export async function deriveFactoryDependenciesVersions<const TContractNames extends ReadonlyArray<string>>(
  factoryVersion: string,
  contractNames: TContractNames,
): Promise<undefined | Record<TContractNames[number], string>> {
  const versions = await Promise.all(contractNames.map((n) => getAvailableVersionEqualOrBelow(n, factoryVersion)))
  if (versions.some((version) => !version)) {
    return undefined
  }
  return versions.reduce<Record<string, string>>((acc, version, i) => {
    if (!version) throw new Error('Unreachable case: version is undefined')
    acc[contractNames[i]] = version
    return acc
  }, {}) as Record<TContractNames[number], string>
}

export async function retrieveReleasedContractArtifact(contractName: string, version: string) {
  const buildInfoPath = path.join(GENERATED_DELTA_BUILD_INFOS_ARTIFACTS_FOLDER, `${version}.json`)
  const buildInfoExist = await fs.stat(buildInfoPath).catch(() => false)
  if (!buildInfoExist) {
    throw new Error(
      `The build info for version ${version} has not been found at ${buildInfoPath}. Please make sure that this release exists and then run the generation script \`yarn release:generate-delta\`.`,
    )
  }

  const contractArtifactPath = path.join(GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER, contractName, `${version}.json`)
  const contractFolderExist = await fs.stat(contractArtifactPath).catch(() => false)
  if (!contractFolderExist) {
    throw new Error(
      `The contract artifact at ${contractArtifactPath} has not been found. Please make sure that this contract has been released and then run the generation script \`yarn release:generate-delta\`.`,
    )
  }

  const contractArtifact = await fs.readFile(contractArtifactPath, 'utf8')
  const contractArtifactJson = JSON.parse(contractArtifact)
  const sourceName = contractArtifactJson.sourceName

  const buildInfo = await fs.readFile(buildInfoPath, 'utf8')
  const buildInfoJson = JSON.parse(buildInfo)
  const contractBuildInfo = buildInfoJson.output.contracts[sourceName][contractName]

  return {
    abi: contractBuildInfo.abi,
    bytecode: `0x${contractBuildInfo.evm.bytecode.object}`,
    deployedBytecode: `0x${contractBuildInfo.evm.deployedBytecode.object}`,
    gasEstimates: contractBuildInfo.evm.gasEstimates,
    methodIdentifiers: contractBuildInfo.evm.methodIdentifiers,
    devdoc: contractBuildInfo.devdoc,
    userDoc: contractBuildInfo.userdoc,
    storageLayout: contractBuildInfo.storageLayout,
    metadata: contractBuildInfo.metadata,
    linkReferences: contractBuildInfo.evm.bytecode.linkReferences,
  }
}
