import { HardhatUserConfig } from 'hardhat/config'
import '@nomicfoundation/hardhat-toolbox'
import 'hardhat-deploy'
import 'dotenv/config'
import { config as baseConfig } from './hardhat.config'

const config: HardhatUserConfig = {
  ...baseConfig,
  paths: {
    ...baseConfig.paths,
    cache: undefined,
    artifacts: `./releases/tmp/artifacts`,
  },
}

export default config
