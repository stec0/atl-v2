import * as tdly from '@tenderly/hardhat-tenderly'
import { HardhatUserConfig } from 'hardhat/config'
import '@nomicfoundation/hardhat-toolbox'
import 'hardhat-contract-sizer'
import '@nomicfoundation/hardhat-ethers'
import 'hardhat-deploy'
import 'hardhat-deploy-ethers'
import '@typechain/hardhat'
import 'hardhat-preprocessor'
import '@openzeppelin/hardhat-upgrades'
import 'dotenv/config'
import '@primitivefi/hardhat-dodoc'
import fs from 'fs'

tdly.setup({ automaticVerifications: false })

export const config: HardhatUserConfig = {
  tenderly: {
    project: 'project',
    username: 'steco',
    privateVerification: true,
  },
  namedAccounts: {
    deployer: {
      default: 0, // First account is taken as deployer
    },
    governance: {
      localhost: 1,
      goerli: 1,
      maticmum: 1,
      maticamoy: 1,
      modetestnet: 1,
      'matic-staging': '0x5D4bBc55b95ec450c6B59A9EB3C5F70cE7587e8a', // test safe wallet
      polygon: '0x36412AC3A59Db81696d73d4Eb1dFEB6040C7A215',
      mode: '0x324A43bCA818D6528d1e7B55C6801e9f2500399b',
    },
    poolsController: {
      maticmum: '0x4327faF5a93757a6202EfA0686719E0ae0EE73C9',
      polygon: '0xbc13e1B5DA083b10622Ff5B52c9cFa1912F10B1F',
    },
    positionManager: {
      maticmum: '0x6773EfFeBD2E405E99a97caF039e430c33E1Eb9f',
      polygon: '0x55E4e70a725C1439dac6B9412B71fC8372Bd73e9',
    },
    dai: {
      mainnet: '0x6b175474e89094c44da98b954eedeac495271d0f',
      'matic-staging': '0x8f3cf7ad23cd3cadbd9735aff958023239c6a063',
      polygon: '0x8f3cf7ad23cd3cadbd9735aff958023239c6a063',
      goerli: '0xBa8DCeD3512925e52FE67b1b5329187589072A55',
      // maticmum: '0xF14f9596430931E177469715c591513308244e8F', // Compatible Aave V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
      // maticmum: '0x001B3B4d0F3714Ca98ba10F6042DaEbF0B1B7b6F', // Compatible Aave V2 but fully minted / faucet not working
    },
    'atl-dai': {
      // Token controlled by Atlendis, not compatible with Aave
      maticmum: '0xF1c7F2990Bba04E6fd190Af07032A818398B1Fc2',
      maticamoy: '0x234d362c059e0aefafe31b99b17667a98ea09f24',
      modetestnet: '0x234d362c059E0AEFafE31b99B17667a98eA09f24',
    },
    usdc: {
      mainnet: '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48',
      'matic-staging': '0x3c499c542cef5e3811e1192ce70d8cc03d5c3359',
      polygon: '0x3c499c542cef5e3811e1192ce70d8cc03d5c3359',
      goerli: '0x65aFADD39029741B3b8f0756952C74678c9cEC93',
      mode: '0xd988097fb8612cc24eeC14542bC03424c656005f',
      // maticmum: '0xe9DcE89B076BA6107Bb64EF30678efec11939234', // Compatible Aave V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
      // maticmum: '0x2058A9D7613eEE744279e3856Ef0eAda5FCbaA7e', // Compatible Aave V2 but fully minted / faucet not working
    },
    usdce: {
      'matic-staging': '0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174',
      polygon: '0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174',
    },
    'atl-usdc': {
      // Token controlled by Atlendis, not compatible with Aave
      maticmum: '0xF7E6857241F08aF0A23f4021aC1167Ad8db2EC7f',
      maticamoy: '0x235851380f9903775c64cacf7061247c4a23d8fd',
      modetestnet: '0x235851380f9903775c64cacF7061247C4A23D8FD',
    },
    usdt: {
      mainnet: '0xdac17f958d2ee523a2206206994597c13d831ec7',
      'matic-staging': '0xc2132D05D31c914a87C6611C10748AEb04B58e8F',
      polygon: '0xc2132D05D31c914a87C6611C10748AEb04B58e8F',
      goerli: '0x2E8D98fd126a32362F2Bd8aA427E59a1ec63F780',
      maticmum: '0xAcDe43b9E5f72a4F554D4346e69e8e7AC8F352f0', // Compatible Aave V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
      // maticmum: '0xBD21A10F619BE90d6066c941b04e340841F1F989', // Compatible Aave V2 but fully minted / faucet not working
    },
    ageur: {
      mainnet: '0x1a7e4e63778B4f12a199C062f3eFdD288afCBce8',
      'matic-staging': '0xE0B52e49357Fd4DAf2c15e02058DCE6BC0057db4',
      polygon: '0xE0B52e49357Fd4DAf2c15e02058DCE6BC0057db4',
      maticmum: '0x1870299d37aa5992850156516DD81DcBf98f2b1C',
    },
    wbtc: {
      mainnet: '0x2260fac5e5542a773aa44fbcfedf7c193bc2c599',
      'matic-staging': '0x1bfd67037b42cf73acf2047067bd4f2c47d9bfd6',
      polygon: '0x1bfd67037b42cf73acf2047067bd4f2c47d9bfd6',
      goerli: '0x45AC379F019E48ca5dAC02E54F406F99F5088099',
      maticmum: '0x97e8dE167322a3bCA28E8A49BC46F6Ce128FEC68', // Compatible Aave V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
      // maticmum: '0x0d787a4a1548f673ed375445535a6c7A1EE56180', // Compatible Aave V2 but fully minted / faucet not working
    },
    weth: {
      mainnet: '0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2',
      'matic-staging': '0x7ceb23fd6bc0add59e62ac25578270cff1b9f619',
      polygon: '0x7ceb23fd6bc0add59e62ac25578270cff1b9f619',
      goerli: '0xCCB14936C2E000ED8393A571D15A2672537838Ad',
      maticmum: '0xD087ff96281dcf722AEa82aCA57E8545EA9e6C96', // Compatible Aave V2 and V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
    },
    wmatic: {
      'matic-staging': '0x0d500b1d8e8ef31e21c99d1db9a6444d3adf1270',
      polygon: '0x0d500b1d8e8ef31e21c99d1db9a6444d3adf1270',
      maticmum: '0xf237dE5664D3c2D2545684E76fef02A3A58A364c', // Compatible Aave V3 -> faucet: https://app.aave.com/faucet/?marketName=proto_mumbai_v3
      // maticmum: '0x9c3C9283D3e44854697Cd22D3Faa240Cfb032889', // Compatible Aave V2
    },
    aaveV2: {
      mainnet: '0x7d2768dE32b0b80b7a3454c06BdAc94A69DDc7A9',
      'matic-staging': '0x8dFf5E27EA6b7AC08EbFdf9eB090F32ee9a30fcf',
      polygon: '0x8dFf5E27EA6b7AC08EbFdf9eB090F32ee9a30fcf',
      goerli: '0x4bd5643ac6f66a5237E18bfA7d47cF22f1c9F210',
      maticmum: '0x9198F13B08E299d85E096929fA9781A1E3d5d827',
    },
    aaveV3: {
      mainnet: '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2',
      'matic-staging': '0x794a61358D6845594F94dc1DB02A252b5b4814aD',
      polygon: '0x794a61358D6845594F94dc1DB02A252b5b4814aD',
      goerli: '0x7b5C526B7F8dfdff278b4a3e045083FBA4028790',
      maticmum: '0x0b913A76beFF3887d35073b8e5530755D60F78C7',
    },
  },
  networks: {
    localhost: {
      chainId: 31337,
    },
    modetestnet: {
      url: process.env.MODETESTNET_RPC_URL || '',
      chainId: 919,
      accounts: { mnemonic: process.env.MNEMONIC || '' },
    },
    mode: {
      url: process.env.MODE_RCP_URL || '',
      chainId: 34443,
      accounts: { mnemonic: process.env.MODE_MAINNET_MNEMONIC || '' },
    },
    maticamoy: {
      chainId: 80002,
      url: process.env.AMOY_RPC_URL || '',
      accounts: { mnemonic: process.env.MNEMONIC || '' },
      verify: {
        etherscan: {
          apiKey: process.env.POLYGON_SCAN_API_KEY || '',
        },
      },
    },
    maticmum: {
      chainId: 80001,
      url: process.env.MUMBAI_RPC_URL || '',
      accounts: { mnemonic: process.env.MNEMONIC || '' },
    },
    goerli: {
      chainId: 5,
      url: process.env.GOERLI_RPC_URL || '',
      accounts: { mnemonic: process.env.MNEMONIC || '' },
    },
    'matic-staging': {
      chainId: 137,
      url: process.env.POLYGON_RPC_URL || '',
      accounts: { mnemonic: process.env.MNEMONIC || '' },
    },
    polygon: {
      chainId: 137,
      url: process.env.POLYGON_RPC_URL || '',
      accounts: { mnemonic: process.env.MNEMONIC || '' },
    },
  },
  etherscan: {
    apiKey: {
      polygon: process.env.POLYGON_SCAN_API_KEY || '',
      polygonMumbai: process.env.POLYGON_SCAN_API_KEY || '',
      goerli: process.env.ETHERSCAN_API_KEY || '',
    },
  },
  solidity: {
    version: '0.8.13',
    settings: {
      optimizer: {
        enabled: true,
        runs: 200,
      },
      evmVersion: 'london',
    },
  },
  typechain: {
    outDir: 'typechain',
  },
  paths: {
    sources: './src', // Use ./src rather than ./contracts as Hardhat expects
    cache: './cache_hardhat', // Use a different cache for Hardhat than Foundry
  },
  dodoc: {
    outputDir: './docs/generated',
    // To be filled with new interfaces
    include: [
      'IFactoryRegistry',
      'IProductFactory',
      'ILoan',
      'IRewardsManager',
      'IRCLRewardsManager',
      'ILoanRewardsManager',
      'IContinuousERC20Rewards',
      'IContinuousRewardsModule',
      'ICustodianRewards',
      'IRewardsModule',
      'ITermERC20Rewards',
      'ITermRewardsModule',
    ],
  },
  // This fully resolves paths for imports in the ./lib directory for Hardhat
  preprocess: {
    eachLine: () => ({ transform, settings: { comment: true } }),
  },
}

function transform(line: string) {
  if (line.match(/^\s*import /i)) {
    getRemappings().forEach(([find, replace]) => {
      if (line.match(find)) {
        line = line.replace(find, replace)
      }
    })
  }
  return line
}

function getRemappings() {
  return fs
    .readFileSync('remappings.txt', 'utf8')
    .split('\n')
    .filter(Boolean) // remove empty lines
    .map((line) => line.trim().split('='))
}

export default config
