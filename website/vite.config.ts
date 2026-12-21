import { svelte } from '@sveltejs/vite-plugin-svelte'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig, type Connect } from 'vite'
import { fileURLToPath } from 'node:url'

const base = (process.env.BASE_PATH ?? '') + '/'
// Serve the handbook’s directory indexes in development as a static host would.
const docPages: Connect.NextHandleFunction = (req, res, next) => {
  const [path, query] = (req.url ?? '').split('?')
  const docs = base + 'docs'
  if (path === docs) {
    res.writeHead(301, { Location: docs + '/' })
    res.end()
    return
  }
  if (
    path.startsWith(docs + '/') &&
    !path.endsWith('/index.html') &&
    (path.endsWith('/') ||
      path.startsWith(docs + '/documentation/') ||
      path.startsWith(docs + '/tutorials/'))
  ) {
    req.url = path.replace(/\/$/, '') + '/index.html' + (query ? '?' + query : '')
  }
  next()
}
export default defineConfig(({ isSsrBuild }) => ({
  base,
  publicDir: 'static',
  plugins: [
    svelte(),
    tailwindcss(),
    {
      name: 'handbook-indexes',
      configureServer(server) {
        server.middlewares.use(docPages)
      },
      configurePreviewServer(server) {
        server.middlewares.use(docPages)
      },
    },
  ],
  resolve: { alias: { $lib: fileURLToPath(new URL('./src/lib', import.meta.url)) } },
  // Prerendered pages need the styles of lazy components even without JavaScript.
  build: { outDir: 'build', copyPublicDir: !isSsrBuild, cssCodeSplit: false },
}))
