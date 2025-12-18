import * as fs from 'fs/promises'
import { getHardhatNetworkName } from '..'

export type ProxyConfiguration = {
  proxy: string
  implementation: string
  governance: string
  createdAt: string
}
type Tracker = {
  _comment: string
  latest: ProxyConfiguration
  previous: ProxyConfiguration[]
}
export async function registerLatestFactoryRegistry(payload: {
  proxy: string
  implementationAddress: string
  governance: string
}) {
  const addendum = getHardhatNetworkName()
  const path = `.openzeppelin/factory-registry-${addendum}.json`
  let previousConfigurations: ProxyConfiguration[]
  try {
    const content = await fs.readFile(path, 'utf8')
    const existingConfiguration: Tracker = JSON.parse(content)
    previousConfigurations = [existingConfiguration.latest, ...existingConfiguration.previous]
  } catch {
    previousConfigurations = []
  }
  const newConfiguration: Tracker = {
    _comment: `🐔 🐔 🐔 THIS FILE WAS AUTOMATICALLY GENERATED, modify at your own risk 🐔 🐔 🐔`,
    latest: {
      proxy: payload.proxy,
      implementation: payload.implementationAddress,
      governance: payload.governance,
      createdAt: new Date().toISOString(),
    },
    previous: previousConfigurations,
  }
  const content = JSON.stringify(newConfiguration, null, 4)
  await fs.writeFile(path, content)
}

export async function retrieveLatestFactoryRegistry() {
  const addendum = getHardhatNetworkName()
  const path = `.openzeppelin/factory-registry-${addendum}.json`
  try {
    const content = await fs.readFile(path, 'utf8')
    const existingConfiguration: Tracker = JSON.parse(content)
    return existingConfiguration.latest
  } catch {
    return null
  }
}
