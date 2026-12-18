// Run from website/ with Playwright Chromium, Poppler and zip installed.
// The masters are the original 32px ghost grid and Geist SemiBold outlines.
import { readFile, writeFile, copyFile, mkdir, mkdtemp, rm } from 'node:fs/promises'
import { execFileSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { resolve, join } from 'node:path'
import { chromium } from 'playwright'
import { company, product, brands, layouts } from '../src/lib/press.mjs'
import { footage } from './brand/footage.mjs'
import { guide } from './brand/guide.mjs'

const out = resolve('static/press-kit')
const work = await mkdtemp(join(tmpdir(), 'spook-press-'))
const browser = await chromium.launch()
const text = (file) => readFile(file, 'utf8')
async function master(id) {
  const source = await text('scripts/brand/' + id + '.svg')
  return {
    width: Number(source.match(/viewBox="0 0 (\d+)/)[1]),
    paths: source.slice(source.indexOf('>') + 1, source.indexOf('</svg>')),
  }
}
const svg = (width, height, body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">${body}</svg>`
const ghost = (await master('ghost')).paths
const mark = (app, radius = 29) =>
  app
    ? `<rect width="128" height="128" rx="${radius}" fill="currentColor"/><g transform="translate(16 16) scale(3)" fill="var(--face)">${ghost}</g>`
    : `<g transform="scale(4)" fill="currentColor">${ghost}</g>`
const ink = (white) => (white ? 'color:white;--face:black' : 'color:black;--face:white')
const group = (x, y, body, scale = 1) =>
  `<g transform="translate(${x} ${y}) scale(${scale})">${body}</g>`

try {
  await mkdir(out, { recursive: true })
  const page = await browser.newPage({ offline: true })
  const print = async (source, path) => {
    await page.setContent(source)
    await page.evaluate(() => document.fonts.ready)
    await page.pdf({ path, printBackground: true, preferCSSPageSize: true })
  }
  async function png(source, width, height, path) {
    await page.setViewportSize({ width, height })
    await page.setContent(
      `<style>body{margin:0}svg{width:100%;height:100%;display:block}</style>${source}`,
    )
    await page.screenshot({ path, omitBackground: true })
  }
  await writeFile(
    join(out, 'favicon.svg'),
    svg(
      128,
      128,
      `<style>svg{${ink(false)}}@media(prefers-color-scheme:dark){svg{${ink(true)}}}</style>${mark(true)}`,
    ),
  )
  await png(
    svg(128, 128, `<g style="${ink(false)}">${mark(true, 0)}</g>`),
    180,
    180,
    join(out, 'touch.png'),
  )

  const art = {}
  for (const id of Object.keys(brands)) {
    const { width: w, paths } = await master(id)
    // Stacked marks match the full ink height.
    // The company ghost has one empty row on each side of its 32px grid.
    await page.setContent(svg(w, 88, paths))
    const box = await page.locator('svg').evaluate((el) => {
      const { x, y, width, height } = el.getBBox()
      return { x, y, width, height }
    })
    const inset = id === 'spooktacular' ? 0 : 4
    const scale = (128 - 2 * inset) / box.height
    const length = Math.ceil(box.width * scale)
    // Match Brand.svelte at the masters' 80px type size. Center on the
    // capitals above the 64px baseline. The descenders hang below the mark.
    const tile = id === 'spooktacular' ? 0.76 : 0.81
    const gap = id === 'spooktacular' ? 0.24 : 0.1
    const side = tile * 80
    const start = (tile + gap) * 80
    for (const color of ['black', 'white']) {
      const white = color === 'white'
      const face = mark(id === 'spooktacular')
        .replaceAll('currentColor', color)
        .replaceAll('var(--face)', white ? 'black' : 'white')
      const type = `<g fill="${color}">${paths}</g>`
      const letters = group(-box.x * scale, inset - box.y * scale, type, scale)
      const forms = {
        horizontal: [
          Math.ceil(w + start),
          88,
          group(0, 36.4 - side / 2, face, side / 128) + group(start, 0, type),
        ],
        stacked: [length, 296, group((length - 128) / 2, 0, face) + group(0, 168, letters)],
        mark: [128, 128, face],
        wordmark: [w, 88, type],
      }
      for (const key of Object.keys(layouts)) {
        const name = [id, key, color].join('-')
        const [width, height, body] = forms[key]
        const source = svg(width, height, body)
        art[name] = source
        await writeFile(join(out, name + '.svg'), source + '\n')
        const size = key === 'mark' ? 1024 : 2400
        await png(source, size, Math.round((size * height) / width), join(out, name + '.png'))
        await print(
          `<style>@page{size:${width}px ${height}px;margin:0}body{margin:0}svg{display:block}</style>${source}`,
          join(work, 'print.pdf'),
        )
        execFileSync('pdftops', [
          '-eps',
          '-f',
          '1',
          '-l',
          '1',
          join(work, 'print.pdf'),
          join(work, name + '.eps'),
        ])
        for (const ext of ['svg', 'png'])
          await copyFile(join(out, name + '.' + ext), join(work, name + '.' + ext))
      }
    }
  }
  const font = async (name) =>
    (
      await readFile(
        `node_modules/@fontsource-variable/${name}/files/${name}-latin-wght-normal.woff2`,
      )
    ).toString('base64')
  const styles = `@font-face{font-family:Geist;src:url(data:font/woff2;base64,${await font('geist')});font-weight:100 900}
    @font-face{font-family:Mono;src:url(data:font/woff2;base64,${await font('geist-mono')});font-weight:100 900}`
  const guideName = 'Spooktacular-brand-guide.pdf'
  await print(guide(styles, art), join(out, guideName))
  await copyFile(join(out, guideName), join(work, guideName))
  await rm(join(work, 'print.pdf'))
  await copyFile('node_modules/@fontsource-variable/geist/LICENSE', join(work, 'Geist-license.txt'))
  await writeFile(
    join(work, 'About.txt'),
    `Spooktacular\n\n${product}\n\n${company}\n\nProduct   https://spooktacular.io/\nCompany   https://spookylabs.ai/\nPlatform  Apple Silicon, macOS 27 or later\nCLI       spook\nLicense   MIT (software)\nReleases  https://github.com/Spooky-Labs/spooktacular/releases\n\nCredit the images and animation to Spooky Labs Inc.\n`,
  )
  for (const color of ['black', 'white']) {
    await page.setViewportSize({ width: 1120, height: 240 })
    await page.setContent(
      `<style>${styles}body{margin:0}div{display:flex;gap:19px;align-items:center;justify-content:center;box-sizing:border-box;border:4px solid;border-radius:40px;width:1120px;height:240px;color:${color};font:550 70px Geist;letter-spacing:-3px}svg{width:66px;height:66px}</style><div>${art['spooktacular-mark-' + color]} Powered by Spooktacular</div>`,
    )
    await page.evaluate(() => document.fonts.ready)
    await page.screenshot({
      path: join(work, 'powered-by-' + color + '.png'),
      omitBackground: true,
    })
  }
  // Capture the real product illustrations from the built site without contacting GitHub.
  const { preview } = await import('vite')
  const server = await preview({ preview: { host: '127.0.0.1', port: 4271, open: false } })
  try {
    const url = server.resolvedUrls.local[0]
    for (const mode of ['light', 'dark']) {
      const shot = await browser.newPage({
        viewport: { width: 1440, height: 700 },
        deviceScaleFactor: 2,
        colorScheme: mode,
        reducedMotion: 'reduce',
      })
      await shot.route('**/*', (route) =>
        route.request().url().startsWith(url) ? route.continue() : route.abort(),
      )
      await shot.goto(url)
      await shot.getByRole('slider', { name: 'VM animation' }).waitFor()
      await shot
        .locator('html')
        .evaluate((el, m) => el.classList.toggle('dark', m === 'dark'), mode)
      await shot.evaluate(() => document.fonts.ready)
      await shot.screenshot({ path: join(out, 'spooktacular-' + mode + '.png') })
      await copyFile(
        join(out, 'spooktacular-' + mode + '.png'),
        join(work, 'spooktacular-' + mode + '.png'),
      )
      if (mode === 'dark') {
        const clip = 'spooktacular.mp4'
        await footage(shot, work, join(out, clip))
        await copyFile(join(out, clip), join(work, clip))
      }
      await shot.close()
    }
  } finally {
    await server.close()
  }
  const zip = 'Spooktacular-press-kit.zip'
  execFileSync('zip', ['-qXr', join(work, zip), '.', '-x', '*.zip', 'frames/*'], { cwd: work })
  await copyFile(join(work, zip), join(out, zip))
} finally {
  await browser.close()
  await rm(work, { recursive: true, force: true })
}
