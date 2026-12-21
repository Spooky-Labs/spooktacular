// Export the rendered site diagrams as self-contained images for GitHub.
// Read only the local static build. Do not run site scripts or fetch resources.
import { readFile, writeFile } from 'node:fs/promises'
import { chromium } from 'playwright'

const read = (file) => readFile(file, 'utf8')
const ghost = 'data:image/png;base64,' + (await readFile('static/ghost.png')).toString('base64')
const machines = await read('src/lib/machines.css')
const handbook = await read('src/handbook.css')
const topology = (await read('src/lib/Topology.svelte')).split('<style>')[1].split('</style>')[0]
const diagrams = [
  ['first-boot', 'guestaccess', '[data-scene="stage"]'],
  ['banner', '', 'svg.map'],
  ['run', 'architecture', '[data-scene="Control"]'],
  ['recipe', 'environments', '[data-scene="recipe"]'],
  ['guest-storage', 'independentstorage', '[data-scene="disks"]'],
  ['template', '', '[data-scene="branch"]'],
  ['snapshot', 'storage', '[data-scene="stack"]'],
  ['access', 'guestaccess', '[data-scene="Access"]'],
  ['shutdown', 'lifecycle', '[data-scene="Shutdown"]'],
]
// Keep the standalone DocC catalog in sync with the web diagrams.
const resources = '../Documentation/SpookCore.docc/Resources/'
const fallback = { run: 'Control', access: 'Access', shutdown: 'Shutdown' }
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ offline: true })
  for (const [name, guide, selector] of diagrams) {
    const dir = guide ? 'docs/documentation/spooktacular/' + guide + '/' : ''
    const html = await read('build/' + dir + 'index.html')
    const svg = await page.evaluate(
      ({ html, selector, css, ghost }) => {
        const doc = new DOMParser().parseFromString(html, 'text/html')
        const scene = doc.querySelector(selector)
        if (!scene) throw Error('Missing diagram ' + selector)
        const art = scene.matches('svg') ? scene : scene.querySelector('svg')
        const ns = art.namespaceURI
        const root = document.createElementNS(ns, 'svg')
        const box = art.viewBox.baseVal
        root.setAttribute('viewBox', art.getAttribute('viewBox'))
        root.setAttribute('width', box.width)
        root.setAttribute('height', box.height)
        const style = document.createElementNS(ns, 'style')
        root.append(style)
        if (scene.closest('.workflow')) {
          root.classList.add('workflow')
          art.classList.add('scene', 'mini-art')
          art.dataset.scene = scene.dataset.scene
        }
        if (scene.closest('.sequence')) root.classList.add('sequence')
        if (scene.matches('.map')) {
          // The website's interactive controls sit above the drawing.
          doc.querySelectorAll('.figure .toggle button').forEach((button, i) => {
            const label = document.createElementNS(ns, 'text')
            label.setAttribute('x', i ? '511' : '159')
            label.setAttribute('y', '24')
            label.textContent = button.textContent.trim()
            art.querySelector('.captions').append(label)
          })
        } else art.classList.add('playing')
        root.append(art)
        for (const img of art.querySelectorAll('image')) img.setAttribute('href', ghost)
        for (const node of [art, ...art.querySelectorAll('*')]) {
          for (const token of [...node.classList])
            if (token.startsWith('svelte-')) node.classList.remove(token)
        }
        const comments = document.createNodeIterator(art, NodeFilter.SHOW_COMMENT)
        for (let node; (node = comments.nextNode());) node.remove()
        // Keep the site's keyframes and reduced-motion rules. Drop unrelated page layout.
        const sheet = new CSSStyleSheet()
        sheet.replaceSync(css)
        function styles(rules) {
          return [...rules]
            .map((rule) => {
              if (rule instanceof CSSMediaRule)
                return '@media ' + rule.conditionText + '{' + styles(rule.cssRules) + '}'
              if (rule instanceof CSSStyleRule && !root.querySelector(rule.selectorText)) return ''
              return rule.cssText
                .split('\n')
                .map((line) => line.trimEnd())
                .join('\n')
            })
            .filter(Boolean)
            .join('\n')
        }
        style.textContent = `
        :root {--foreground:#222;--background:white;--signal:#006b53;--muted-foreground:#444;
          --bright:#333;--edge:#858585;--rim:#aaa;color:var(--foreground);font-family:ui-monospace,monospace}
        ${styles(sheet.cssRules)}
        @media ${scene.matches('.map') ? 'all' : '(prefers-color-scheme:dark)'} {
          :root, .scene {--background:#0d1117;--foreground:#eee;--muted-foreground:#ddd;
            --bright:#ddd;--edge:#949494;--rim:#dadada;--signal:#59ffd7}
        }
      `
        return new XMLSerializer().serializeToString(root)
      },
      {
        html,
        selector,
        ghost,
        css:
          machines +
          '\n' +
          (name === 'banner' ? topology : handbook.slice(handbook.indexOf('.sequence {'))),
      },
    )
    const filename = fallback[name]
    if (filename) {
      // SVGs loaded as images can start animating even in a reduced-motion context.
      // Always capture the completed diagram.
      const image = 'data:image/svg+xml;base64,' + Buffer.from(
        svg.replace('</style>', '*{animation:none!important}</style>'),
      ).toString('base64')
      for (const dark of [false, true]) {
        for (const scale of [1, 2]) {
          const still = await browser.newPage({
            offline: true, reducedMotion: 'reduce', deviceScaleFactor: scale,
            colorScheme: dark ? 'dark' : 'light',
          })
          try {
            await still.setContent(`<body style="margin:0;background:${dark ? '#0d1117' : '#fff'}"><img src="${image}" alt="">`)
            await still.locator('img').evaluate((img) => img.decode())
            const suffix = (dark ? '~dark' : '') + (scale === 2 ? '@2x' : '')
            await still.locator('img').screenshot({ path: resources + filename + suffix + '.png' })
          } finally {
            await still.close()
          }
        }
      }
    }
    if (name === 'access') continue
    const output =
      name === 'banner'
        ? `<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="400" viewBox="0 0 1280 400" role="img" aria-labelledby="title desc">
  <title id="title">Spooktacular — macOS VMs on Apple Silicon</title>
  <desc id="desc">spookylabs$ spook run dev starts a virtual Mac alongside build on one Mac mini host.</desc>
  <rect width="1280" height="400" fill="#0d1117"/>
  <text x="65" y="111" font-family="monospace" font-size="29" fill="#fafafa"><tspan fill="#59ffd7">spookylabs$</tspan> spook run dev</text>
  <g font-family="Helvetica Neue,Arial,sans-serif">
    <text x="58" y="231" textLength="583" lengthAdjust="spacingAndGlyphs" font-size="99" font-weight="bold" letter-spacing="-5" fill="#fafafa">Spooktacular<tspan fill="#59ffd7">.</tspan></text>
    <text x="65" y="300" font-size="37" letter-spacing="-1" fill="#bebebe">macOS VMs on Apple Silicon</text>
  </g>
  <g transform="translate(690 9) scale(.83)">${svg}</g>
</svg>`
        : svg
    await writeFile('../docs/assets/' + name + '.svg', output.trimEnd() + '\n')
  }
} finally {
  await browser.close()
}
