import metadata from './generated/repository.json'
import type { desktopInstaller } from './release.mjs'

export const beta = metadata.desktop as ReturnType<typeof desktopInstaller>
export const image = 'ghcr.io/spooky-labs/spooktacular-server'
export const serverVersion = 'v0.3.0'
export const serverDigest =
  'sha256:41cd5afd92e5b9540386f071642849aceb8a3ef259ee92db40db3bfeb778905d'
export const pull = 'docker pull ' + image + ':' + serverVersion
export const registry =
  'https://github.com/orgs/Spooky-Labs/packages/container/package/spooktacular-server'
