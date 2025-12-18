import fs from 'fs/promises'
import path from 'node:path'
import { GENERATED_DELTA_BUILD_INFOS_ARTIFACTS_FOLDER, GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER } from './constants'

const CONTRACT_NAME = 'NeutralAdapter'
const version_0 = 'v2.1.0'
const version_1 = 'v2.1.1'

async function investigateDifferences() {
  console.log(`Investigating...`)
  const contractArtifact_0 = await fs
    .readFile(path.join(GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER, CONTRACT_NAME, `${version_0}.json`), 'utf-8')
    .then(JSON.parse)
  const buildInfoArtifact_0 = await fs
    .readFile(path.join(GENERATED_DELTA_BUILD_INFOS_ARTIFACTS_FOLDER, `${version_0}.json`), 'utf-8')
    .then(JSON.parse)
  const contractArtifact_1 = await fs
    .readFile(path.join(GENERATED_DELTA_CONTRACTS_ARTIFACTS_FOLDER, CONTRACT_NAME, `${version_1}.json`), 'utf-8')
    .then(JSON.parse)
  const buildInfoArtifact_1 = await fs
    .readFile(path.join(GENERATED_DELTA_BUILD_INFOS_ARTIFACTS_FOLDER, `${version_1}.json`), 'utf-8')
    .then(JSON.parse)

  console.log(`Hello`)

  // Compare the bytecodes by chunks of 32 bytes
  const bytecode_0 = contractArtifact_0.bytecode as string
  const bytecode_1 = contractArtifact_1.bytecode as string
  if (bytecode_0 === bytecode_1) {
    console.log(`Bytecode is the same.`)
    return
  }

  console.log(`\nBytecode is different. Trying to find the difference...\n`)
  let bytecode_0_with_differences = ''
  let bytecode_1_with_differences = ''
  for (let i = 0; i < bytecode_0.length; i += 32) {
    const chunk_0 = bytecode_0.slice(i, i + 32)
    const chunk_1 = bytecode_1.slice(i, i + 32)
    if (chunk_0 !== chunk_1) {
      bytecode_0_with_differences += `\x1b[31m${chunk_0}\x1b[0m`
      bytecode_1_with_differences += `\x1b[31m${chunk_1}\x1b[0m`
    } else {
      bytecode_0_with_differences += chunk_0
      bytecode_1_with_differences += chunk_1
    }
  }

  console.log(`Bytecode 0 with differences: ${bytecode_0_with_differences}`)
  console.log(`Bytecode 1 with differences: ${bytecode_1_with_differences}`)

  // Retrieve the metadata
  const metadata_0 = buildInfoArtifact_0.output.contracts[contractArtifact_0.sourceName][CONTRACT_NAME].metadata
  const metadata_1 = buildInfoArtifact_1.output.contracts[contractArtifact_1.sourceName][CONTRACT_NAME].metadata

  // Compare the metadata
  if (metadata_0 === metadata_1) {
    console.log(`Metadata is the same.`)
    return
  }

  console.log(`\nMetadata is different. Trying to find the difference...\n`)
  // Explore key after key
  const metadata_0_json = JSON.parse(metadata_0)
  const metadata_1_json = JSON.parse(metadata_1)
  const keys_0 = Object.keys(metadata_0_json)
  const keys_1 = Object.keys(metadata_1_json)

  if (keys_0.length !== keys_1.length) {
    console.log(`Metadata keys are different.`)
    return
  }

  let differences = []
  for (const key of keys_0) {
    if (JSON.stringify(metadata_0_json[key]) !== JSON.stringify(metadata_1_json[key])) {
      if (typeof metadata_0_json[key] === 'object' && typeof metadata_1_json[key] === 'object') {
        const subkeys_0 = Object.keys(metadata_0_json[key])
        const subkeys_1 = Object.keys(metadata_1_json[key])
        if (subkeys_0.length !== subkeys_1.length) {
          console.log(`Metadata keys are different.`)
          return
        }
        for (const subkey of subkeys_0) {
          if (JSON.stringify(metadata_0_json[key][subkey]) !== JSON.stringify(metadata_1_json[key][subkey])) {
            differences.push({
              key,
              subkey,
              value_0: metadata_0_json[key][subkey],
              value_1: metadata_1_json[key][subkey],
            })
          }
        }
      } else {
        differences.push({ key, value_0: metadata_0_json[key], value_1: metadata_1_json[key] })
      }
    }
  }

  console.log(`Differences: `, differences[0])
}

investigateDifferences()
