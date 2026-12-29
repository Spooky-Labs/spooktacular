export const repository = 'https://github.com/Spooky-Labs/spooktacular'
export const api = 'https://api.github.com/repos/Spooky-Labs/spooktacular'

// Desktop has its own prerelease tags. Never point a tester to a draft, an
// unstapled candidate, a source archive or a checksum from a different build.
/** @param {any} release */
export function desktopInstaller(release) {
  const tag = release?.tag_name
  if (
    typeof tag !== 'string' ||
    release.draft !== false ||
    release.prerelease !== true ||
    !Array.isArray(release.assets) ||
    !Number.isFinite(Date.parse(release.published_at))
  )
    return null
  const version = /^desktop-v(\d+\.\d+\.\d+-beta\.\d+)$/.exec(tag)?.[1]
  if (!version) return null
  const name = `Spooktacular-Desktop-${version}-macos-arm64.dmg`
  const url = `${repository}/releases/download/${tag}/${name}`
  const find = (suffix) =>
    release.assets.find(
      (a) =>
        a?.name === name + suffix &&
        a.state === 'uploaded' &&
        a.size > 0 &&
        Number.isSafeInteger(a.size) &&
        a.browser_download_url === url + suffix,
    )
  const image = find('')
  const digest = /^sha256:([a-f0-9]{64})$/.exec(image?.digest)?.[1]
  if (!digest || !find('.sha256')) return null
  return {
    version,
    name,
    url,
    digest,
    size: Number(image.size),
    checksum: url + '.sha256',
    notes: repository + '/releases/tag/' + tag,
  }
}

// Use one release for the label, the binary, its verification file and the notes.
// A draft, partial upload or different artifact must never become the installer.
/** @param {any} release */
export function installer(release) {
  const version = release?.tag_name
  if (
    typeof version !== 'string' ||
    !/^v\d+\.\d+\.\d+$/.test(version) ||
    release.draft ||
    release.prerelease ||
    !Array.isArray(release.assets)
  )
    return null
  const name = 'Spooktacular-' + version.slice(1) + '-macos-arm64.pkg'
  const url = repository + '/releases/download/' + version + '/' + name
  const find = (suffix) =>
    release.assets.find(
      (asset) =>
        asset?.name === name + suffix &&
        asset.state === 'uploaded' &&
        asset.size > 0 &&
        asset.browser_download_url === url + suffix,
    )
  const pkg = find('')
  if (!pkg || !find('.sha256') || !Number.isSafeInteger(pkg.size)) return null
  const digest = /^sha256:([a-f0-9]{64})$/.exec(pkg.digest)?.[1]
  return {
    version,
    name,
    published:
      typeof release.published_at === 'string' && Number.isFinite(Date.parse(release.published_at))
        ? release.published_at
        : null,
    url,
    checksum: url + '.sha256',
    notes: repository + '/releases/tag/' + version,
    size: Number(pkg.size),
    digest: digest ?? null,
  }
}
