import { origin } from '../src/lib/link-previews.mjs'
import { mkdir, readFile, writeFile } from 'node:fs/promises'
import { prerender, pages, renderDoc, sequence } from '../.ssr/render.js'
import { handbook } from './handbook.mjs'

const dev = process.argv.includes('--dev')
const output = dev ? 'static/' : 'build/'
const base = (process.env.BASE_PATH ?? '') + '/'
const template = dev
  ? (await readFile('index.html', 'utf8'))
      .replaceAll('%BASE_URL%', base)
      .replace('/src/main.ts', base + 'src/main.ts')
  : await readFile('build/index.html', 'utf8')
if (!template.includes('<!--spook-->') || !template.includes('<!--mode-->'))
  throw Error('Missing page mount point')

async function write(path, { head, body }) {
  const dir = output + path
  await mkdir(dir, { recursive: true })
  await writeFile(
    dir + 'index.html',
    template.replace('<!--mode-->', () => head).replace('<!--spook-->', () => body),
  )
}

if (!dev) for (const [key, { path }] of Object.entries(pages)) await write(path, prerender(key))
const docs = await handbook(base + 'docs/', sequence)
for (const doc of docs.pages)
  await write('docs/' + (doc.route ? doc.route + '/' : ''), renderDoc(doc))
await writeFile(output + 'docs/search.json', JSON.stringify(docs.index))
console.log(`Rendered ${docs.pages.length} static handbook pages.`)

if (!dev) {
  // Keep published symbol bookmarks usable without loading an app or indexing them as articles.
  const aliases = JSON.parse(await readFile('scripts/symbol-links.json', 'utf8'))
  const root = 'docs/documentation/spookcore/'
  for (const [chapter, paths] of Object.entries(aliases)) {
    const target = 'docs/documentation/' + chapter + '/'
    if (!docs.pages.some((page) => page.canonical === target))
      throw Error('Unknown guide ' + target)
    const redirect =
      '<!doctype html><html lang="en"><meta charset="utf-8"><title>Implementation guide</title>' +
      '<link rel="canonical" href="' +
      origin +
      target +
      '"><meta http-equiv="refresh" content="0;url=' +
      base +
      target +
      '"><a href="' +
      base +
      target +
      '">Open implementation guide</a></html>'
    for (const path of paths) {
      if (!/^[a-z0-9_():.-]+(\/[a-z0-9_():.-]+)*$/.test(path) || path.includes('..'))
        throw Error('Invalid symbol path ' + path)
      const dir = output + root + path
      await mkdir(dir, { recursive: true })
      await writeFile(dir + '/index.html', redirect, { flag: 'wx' })
    }
  }

  // A tutorial chapter alias shares the course's canonical URL.
  const paths = new Set([
    ...Object.values(pages).map((p) => p.path),
    ...docs.pages.map((d) => d.canonical),
  ])
  const entries = [...paths]
    .sort()
    .map(
      (path) =>
        '  <url><loc>' + new URL(path, origin).href.replaceAll('&', '&amp;') + '</loc></url>',
    )
  await writeFile(
    'build/sitemap.xml',
    [
      '<?xml version="1.0" encoding="UTF-8"?>',
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
      ...entries,
      '</urlset>',
      '',
    ].join('\n'),
  )
  await writeFile(
    'build/robots.txt',
    'User-agent: *\nAllow: /\n\nSitemap: ' + origin + 'sitemap.xml\n',
  )
}
