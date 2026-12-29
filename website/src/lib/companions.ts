import metadata from './generated/repository.json'
import type { desktopInstaller } from './release.mjs'

export const beta = metadata.desktop as ReturnType<typeof desktopInstaller>
export const image = 'ghcr.io/spooky-labs/spooktacular-server'
export const serverVersion = 'v0.2.0'
export const serverDigest =
  'sha256:6d8f3f12a3c0c037f7d1ba4e31f679aa144d37c757ceb213edf424c18c90db2d'
export const pull = 'docker pull ' + image + ':' + serverVersion
export const registry =
  'https://github.com/orgs/Spooky-Labs/packages/container/package/spooktacular-server'
