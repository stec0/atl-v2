import * as fs from 'fs/promises'

export * from './factory-registry'

export async function ensureFolderExistence(path: string) {
  await fs.readdir(path).catch(async (err) => {
    if (err.code === 'ENOENT') {
      await fs.mkdir(path)
      return
    }
    throw err
  })
}
