import { defineConfig } from '@playwright/test'
const baseURL = 'http://127.0.0.1:4189' + (process.env.BASE_PATH ?? '') + '/'
export default defineConfig({
  testDir: './tests',
  use: { baseURL },
  // Keep the test server on its own port when a developer preview is already open.
  webServer: {
    command: 'npm run preview -- --host 127.0.0.1 --port 4189 --strictPort --bypass-lock',
    url: baseURL,
  },
})
