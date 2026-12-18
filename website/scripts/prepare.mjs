import { marked } from 'marked'
import { diagram } from '../src/lib/diagram.mjs'
import { published, releases } from '../src/lib/project.mjs'
import { api, installer } from '../src/lib/release.mjs'
import { spawnSync } from 'node:child_process'
import { existsSync, statSync } from 'node:fs'
import { cp, mkdir, readdir, readFile, writeFile, rm } from 'node:fs/promises'
import { join } from 'node:path'

const base = process.env.BASE_PATH ?? ''
if (base && !/^([/][\w-]+)+$/.test(base))
  throw Error('BASE_PATH must be empty or a path such as /spooktacular')
const target = base + '/docs'
const site = '../build/WebsiteDocumentation/site'
const home = site + '/documentation/spookcore/index.html'
const inputs = [
  '../LICENSE',
  '../Package.swift',
  '../Sources',
  '../Documentation',
  '../docs/assets',
  '../docs/commands.md',
  '../fastlane/documentation.rb',
]
async function changed(path, date) {
  const s = statSync(path)
  if (s.mtimeMs > date) return true
  if (s.isDirectory())
    for (const name of await readdir(path)) if (await changed(join(path, name), date)) return true
  return false
}
const docc = existsSync(home) && (await readFile(home, 'utf8')).includes(`baseUrl = "${target}/"`)
if (
  !docc ||
  (await Promise.all(inputs.map((p) => changed(p, statSync(home).mtimeMs)))).some(Boolean)
) {
  const result = spawnSync('ruby', ['fastlane/documentation.rb', '--website'], {
    cwd: '..',
    env: { ...process.env, DOCC_BASE_PATH: target },
    stdio: 'inherit',
  })
  if (result.status !== 0)
    throw Error('DocC export failed. Use the project Xcode toolchain on macOS.')
}
const docs = 'static/docs'
await rm(docs, { recursive: true, force: true })
await cp(site + '/images', docs + '/images', { recursive: true })
await writeFile('static/.nojekyll', '')
await mkdir('src/lib/generated', { recursive: true })

await cp('../LICENSE', 'src/lib/generated/LICENSE.txt')

// The HTML and the hydrated view start from the same GitHub revision.
await cp('../ROADMAP.md', 'src/lib/generated/roadmap.md')
const flows = marked.lexer(await readFile('../ROADMAP.md', 'utf8'))
  .filter((token) => token.type === 'code' && token.lang === 'mermaid')
const diagrams = await Promise.all(flows.map((token, index) => diagram(token.text, index)))
await writeFile('src/lib/generated/diagrams.json', JSON.stringify(diagrams) + '\n')
const history = process.env.SITE_METADATA_DIR
  ? published(JSON.parse(await readFile(join(process.env.SITE_METADATA_DIR, 'releases.json'), 'utf8')))
  : await releases(AbortSignal.timeout(8000)).catch(() => [])
await writeFile('src/lib/generated/releases.json', JSON.stringify(history) + '\n')

async function github(path) {
  if (process.env.SITE_METADATA_DIR) {
    const file = path ? 'release.json' : 'repo.json'
    return JSON.parse(await readFile(join(process.env.SITE_METADATA_DIR, file), 'utf8'))
  }
  try {
    const response = await fetch(api + path, { signal: AbortSignal.timeout(5000) })
    if (response.ok) return await response.json()
  } catch {
    /* The navigation still links to GitHub when building offline. */
  }
}
const repo = await github('')
const release = await github('/releases/latest')
// Keep the last good build through rate limits. A fresh, offline checkout
// can still serve the package verified in scripts/verified-release.json.
const file = 'src/lib/generated/repository.json'
const previous = await readFile(file, 'utf8')
  .then(JSON.parse)
  .catch(() => null)
const stars = Number.isSafeInteger(repo?.stargazers_count)
  ? repo.stargazers_count
  : (previous?.stars ?? null)
const fallback = JSON.parse(await readFile('scripts/verified-release.json', 'utf8'))
const selected = installer(release)
  ? release
  : installer(previous?.assets)
    ? previous.assets
    : fallback
const snapshot = installer(selected)
if (!snapshot) throw Error('The verification snapshot must contain an installer and its checksum.')
const assets = {
  tag_name: selected.tag_name,
  published_at: snapshot.published,
  assets: selected.assets
    .filter((a) => a?.name === snapshot.name || a?.name === snapshot.name + '.sha256')
    .map(({ name, browser_download_url, state, size, digest }) => ({
      name,
      browser_download_url,
      state,
      size,
      digest,
    })),
}
await writeFile(file, JSON.stringify({ api, stars, snapshot, assets }) + '\n')
// Preserve the public schema, manual, agent index, release assets and guidance at their
// existing paths. Output stays outside the Swift source and Pages source directories.
await rm('static/assets', { recursive: true, force: true })
const resources = [
  'assets',
  'CNAME',
  'llms.txt',
  'schemas',
  'ThirdPartyNotices.txt',
  'spook.1',
  'commands.md',
  'homebrew.md',
  'ec2-retest.md',
  'ec2-storage.md',
  'openssf.md',
  'silver.md',
  'swift-concurrency.md',
]
for (const relative of resources) {
  await cp(join('../docs', relative), join('static', relative), { recursive: true })
}
