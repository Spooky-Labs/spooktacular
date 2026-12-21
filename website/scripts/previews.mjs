// Run after the SSR build. No network requests or browser runtime on the site.
import { readFile, mkdir } from 'node:fs/promises'
import { chromium } from 'playwright'
import { cards } from '../src/lib/link-previews.mjs'
import { scene } from '../.ssr/render.js'

const data = async (file) => (await readFile(file)).toString('base64')
const ghost = 'data:image/png;base64,' + (await data('static/ghost.png'))
const icon = 'data:image/svg+xml;base64,' + (await data('static/press-kit/spooktacular-horizontal-white.svg'))
const font = await data(
  'node_modules/@fontsource-variable/geist/files/geist-latin-wght-normal.woff2',
)
const css = await readFile('src/lib/machines.css', 'utf8')
await mkdir('static/og', { recursive: true })
const browser = await chromium.launch()
try {
  const page = await browser.newPage({
    viewport: { width: 1200, height: 630 },
    reducedMotion: 'reduce',
    offline: true,
  })
  await page.setContent(`<!doctype html><html lang="en" class="dark"><style>
    ${css}
    @font-face{font-family:Geist;src:url(data:font/woff2;base64,${font});font-weight:100 900}
    body{--background:#080808;--foreground:#fafafa;--signal:#59ffd7;margin:0;background:var(--background);color:var(--foreground);font:600 36px Geist}
    header,footer{display:flex;align-items:center;position:absolute;left:68px}
    header{top:58px;gap:14px;letter-spacing:-1.7px}
    img{height:42px}
    footer{bottom:62px;font:26px monospace;color:var(--signal)}
    h1{position:absolute;left:68px;top:49%;transform:translateY(-50%);margin:0;font-size:76px;line-height:1.05;white-space:pre;letter-spacing:-.058em}
    main{position:absolute;left:618px;right:22px;top:50%;transform:translateY(-50%)}
  </style><header><img src="${icon}" alt="Spooktacular"></header><h1></h1><main></main><footer>spooktacular.io</footer></html>`)
  for (const [id, [heading, art]] of Object.entries(cards)) {
    await page.evaluate(
      async ([heading, svg]) => {
        const title = document.querySelector('h1')
        title.style.fontSize = ''
        title.textContent = heading
        document.querySelector('main').innerHTML = svg
        await document.fonts.ready
        for (let size = 76; title.offsetWidth > 553 && size > 40; size -= 2)
          title.style.fontSize = size + 'px'
        if (title.offsetWidth > 553) throw Error('Preview title overflow')
        await document.querySelector('img').decode()
      },
      [heading, scene(art, ghost)],
    )
    await page.screenshot({ path: 'static/og/' + id + '.png' })
  }
} finally {
  await browser.close()
}
