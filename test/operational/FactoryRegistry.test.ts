import { expect } from 'chai'
import hre from 'hardhat'

describe('Factory Registry - deployment and upgrade', () => {
  async function setup() {
    const factoryRegistryV1 = await hre.ethers.getContractFactory('FactoryRegistry')
    const factoryRegistryV2 = await hre.ethers.getContractFactory('FactoryRegistryV2')
    const { deployer } = await hre.getNamedAccounts()

    return {
      factories: {
        factoryRegistryV1,
        factoryRegistryV2,
      },
      deployer,
    }
  }

  it('Proxy should be deployed and it is possible to upgrade the implementation', async function () {
    const { factories, deployer } = await setup()
    const factoryRegistryV1 = await hre.upgrades.deployProxy(factories.factoryRegistryV1, [deployer], { kind: 'uups' })
    await factoryRegistryV1.deployed()
    expect(await factoryRegistryV1.owner()).to.equal(deployer)
    expect(await factoryRegistryV1.version()).to.equal(1)
    const factoryRegistryV2 = await hre.upgrades.upgradeProxy(factoryRegistryV1.address, factories.factoryRegistryV2, {
      call: 'upgradeVersion',
    })
    await factoryRegistryV2.deployed()
    expect(await factoryRegistryV1.owner()).to.equal(deployer)
    expect(await factoryRegistryV2.version()).to.equal(2)
  })
})
