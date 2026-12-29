import { marked } from 'marked'
import { diagram } from '../src/lib/diagram.mjs'
import { published, releases } from '../src/lib/project.mjs'
import { api, installer, repository, desktopInstaller } from '../src/lib/release.mjs'
import { cp, mkdir, readFile, writeFile, rm } from 'node:fs/promises'
import { join, posix } from 'node:path'
import downloads from './downloads.json' with { type: 'json' }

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
    const file = path.startsWith('/releases/tags/') ? 'desktop.json' : path ? 'release.json' : 'repo.json'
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
const beta = history.find((r) => r.prerelease && /^desktop-v\d+\.\d+\.\d+-beta\.\d+$/.test(r.tag))
const desktop = beta ? desktopInstaller(await github('/releases/tags/' + beta.tag)) : null
if (process.env.SITE_METADATA_DIR && beta && !desktop) throw Error('Incomplete Desktop release')
await writeFile('src/lib/generated/repository.json', JSON.stringify({ stars, snapshot, desktop }) + '\n')
// Keep the public download URLs independent of the source tree.
await rm('static/assets', { recursive: true, force: true })
await cp('../Documentation/Assets', 'static/assets', { recursive: true })
const publicNames = new Map(Object.entries(downloads).map(([name, path]) => [path, name]))
for (const [source, name] of publicNames) {
  const target = join('static', name)
  if (!name.endsWith('.md')) {
    await cp('../' + source, target)
    continue
  }
  // The downloaded Markdown is at the site root. Keep other downloads relative
  // and point repository-only files back to their actual location on GitHub.
  const text = await readFile('../' + source, 'utf8')
  const markdown = text.replace(/\]\(([^)#\s:]+)(#[^)\s]*)?\)/g, (_, href, hash = '') => {
    const file = posix.join(posix.dirname(source), href)
    const url = file.startsWith('Documentation/Assets/')
      ? 'assets/' + posix.basename(file)
      : publicNames.get(file) ?? repository + '/blob/main/' + file
    return '](' + url + hash + ')'
  })
  await writeFile(target, markdown)
}
