import { marked } from 'marked'
import { diagram } from '../src/lib/diagram.mjs'
import { published, releases } from '../src/lib/project.mjs'
import { api, installer, repository } from '../src/lib/release.mjs'
import { cp, mkdir, readFile, writeFile, rm } from 'node:fs/promises'
import { join } from 'node:path'

const base = process.env.BASE_PATH ?? ''
if (base && !/^([/][\w-]+)+$/.test(base))
  throw Error('BASE_PATH must be empty or a path such as /spooktacular')
const docs = 'static/docs'
await rm(docs, { recursive: true, force: true })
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
// The release is a single unit. Never pair a new label with a cached installer.
const stars = Number.isSafeInteger(repo?.stargazers_count) ? repo.stargazers_count : null
const snapshot = installer(release)
await writeFile('src/lib/generated/repository.json', JSON.stringify({ stars, snapshot }) + '\n')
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
  'migration.md',
  'ec2-retest.md',
  'ec2-storage.md',
  'openssf.md',
  'silver.md',
  'swift-concurrency.md',
]
for (const relative of resources) {
  const source = join('../docs', relative)
  const target = join('static', relative)
  if (relative.endsWith('.md')) {
    // Downloads live at the site root, one level above their repository location.
    const text = await readFile(source, 'utf8')
    await writeFile(target, text.replaceAll('](../', '](' + repository + '/blob/main/'))
  } else {
    await cp(source, target, { recursive: true })
  }
}
