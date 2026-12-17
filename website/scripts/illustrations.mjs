// Use the same artwork in the GitHub README and on the web.
import { readFile, writeFile } from 'node:fs/promises'
import { storageDiagram } from '../.ssr/render.js'
const ghost = 'data:image/png;base64,' + (await readFile('static/ghost.png')).toString('base64')
const css = await readFile('src/lib/machines.css', 'utf8')
const svg = storageDiagram(ghost)
  .replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" ')
  .replace('scene mini-art', 'scene mini-art playing')
  .replace(
    '<defs>',
    `<style>
    :root {--foreground:#222;--background:white;--signal:#006b53;color:var(--foreground)}
    ${css.replaceAll('&', '&amp;')}
    @media (prefers-color-scheme:dark) {
      :root.scene {--background:#0d1117;--foreground:#eee;--bright:#ddd;--signal:#59ffd7;}
    }
  </style><defs>`,
  )
await writeFile('../docs/assets/guest-storage.svg', svg + '\n')
