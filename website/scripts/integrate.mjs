import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { prerender, pages } from '../.ssr/render.js'

const template = await readFile('build/index.html', 'utf8')
if (!template.includes('<!--spook-->') || !template.includes('<!--mode-->'))
  throw Error('Missing page mount point')

for (const [key, { path }] of Object.entries(pages)) {
  const { head, body } = prerender(key)
  const dir = 'build/' + path
  await mkdir(dir, { recursive: true })
  // ModeWatcher must initialize before the stylesheet to avoid a flash on first paint.
  await writeFile(
    dir + 'index.html',
    template.replace('<!--mode-->', () => head).replace('<!--spook-->', () => body),
  )
}
