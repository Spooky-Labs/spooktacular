import { test, expect } from '@playwright/test'
import { existsSync, globSync, readFileSync, readdirSync } from 'node:fs'
import { api, repository } from '../src/lib/release.mjs'

const license = readFileSync('../LICENSE', 'utf8').replace(/\s+/g, ' ').trim()

test('footer credits and license work across the site and handbook', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  for (const route of [
    './',
    'features/',
    'server/',
    'desktop/',
    'downloads/',
    'docs/documentation/spooktacular/installation/',
  ]) {
    await page.goto(route)
    const footer = page.locator('footer, .spookfoot').filter({ hasText: 'Cascadia' }).last()
    await expect(footer).toContainText('© 2026 Spooky Labs Inc.')
    await expect(footer).toContainText('Made with 🌲🌲🌲 in Cascadia')
    await expect(footer.getByRole('link', { name: 'Spooky Labs Inc.' })).toHaveAttribute(
      'href',
      'https://spookylabs.ai/',
    )
    await footer.getByRole('link', { name: 'MIT License' }).click()
    await expect(page).toHaveURL(/\/license\/$/)
    await expect(page.locator('article')).toContainText(license, { useInnerText: true })
    await expect(page.getByRole('link', { name: 'View license on GitHub' })).toHaveAttribute(
      'href',
      repository + '/blob/main/LICENSE',
    )
  }
})

test('a rate limit keeps the last real star count and prevents retries', async ({ page }) => {
  let requests = 0
  await page.route(api + '/**', (r) => r.abort())
  await page.route(api, (r) => {
    requests++
    if (requests === 1) return r.fulfill({ json: { stargazers_count: 42 } })
    return r.fulfill({ status: 429, headers: { 'Retry-After': '120' } })
  })
  await page.goto('./')
  const stars = page.getByRole('link', { name: /Star Spooktacular/ })
  await expect(stars).toContainText('42')
  await page.reload()
  await expect
    .poll(() => page.evaluate(() => Number(localStorage.getItem('spooktacular:retry-at'))))
    .toBeGreaterThan(Date.now())
  await page.goto('features/')
  await expect(stars).toContainText('42')
  expect(requests).toBe(2)
})

test('the license is present on a narrow screen without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    baseURL,
    viewport: { width: 320, height: 710 },
  })
  await page.goto('license/')
  await expect(page.locator('article')).toContainText(license, { useInnerText: true })
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
  await page.close()
})

test('published Markdown links and prerendered page assets resolve in the Pages artifact', async ({
  page,
  baseURL,
}) => {
  const root = new URL(baseURL!)
  const urls = new Set<string>()
  const guides = [
    ...readdirSync('..').filter((name) => name.endsWith('.md')),
    ...globSync('Documentation/**/*.md', { cwd: '..' }),
    'fastlane/notes.md',
    'examples/README.md',
    'website/README.md',
  ]
  for (const file of guides) {
    const text = readFileSync('../' + file, 'utf8')
    for (const [, path] of text.matchAll(/\]\(https:\/\/spooktacular\.io\/([^)]*)\)/g)) {
      urls.add(new URL(path, root).href)
    }
  }
  await page.route('https://api.github.com/**', (route) => route.abort())
  for (const path of [
    './',
    'downloads/',
    'license/',
    'features/',
    'server/',
    'desktop/',
    'roadmap/',
    'changelog/',
    'press/',
  ]) {
    await page.goto(path)
    const links = await page
      .locator('a[href], img[src], script[src], link[href]')
      .evaluateAll((elements) =>
        elements.map(
          (el) =>
            new URL(el.getAttribute('href') ?? el.getAttribute('src')!, document.baseURI).href,
        ),
      )
    for (const link of links) urls.add(link)
  }
  for (const href of urls) {
    const url = new URL(href)
    if (url.origin !== root.origin) continue
    expect(url.pathname.startsWith(root.pathname), href).toBeTruthy()
    const path = 'build/' + decodeURIComponent(url.pathname.slice(root.pathname.length))
    const file = path.endsWith('/') ? path + 'index.html' : path
    expect(existsSync(file), href).toBeTruthy()
    if (url.hash)
      expect(readFileSync(file, 'utf8'), href).toContain('id="' + url.hash.slice(1) + '"')
  }
})

test('published downloads and links within them survive source moves', () => {
  const prefix = repository + '/blob/main/'
  for (const name of [
    'commands.md',
    'desktop.md',
    'registry.md',
    'launch-templates.md',
    'server.md',
    'ec2-retest.md',
    'ec2-storage.md',
    'homebrew.md',
    'migration.md',
    'openssf.md',
    'silver.md',
    'swift-concurrency.md',
  ]) {
    const text = readFileSync('build/' + name, 'utf8')
    for (const [, href] of text.matchAll(/\]\(([^)#\s]+)(?:#[^)]*)?\)/g)) {
      if (href.startsWith(prefix)) {
        expect(existsSync('../' + href.slice(prefix.length)), href).toBeTruthy()
      } else if (!href.includes(':')) {
        expect(href, name).not.toContain('../')
        expect(existsSync('build/' + href), href).toBeTruthy()
      }
    }
  }
  for (const name of ['spook.1', 'ThirdPartyNotices.txt']) {
    expect(readFileSync('build/' + name, 'utf8')).toBe(
      readFileSync('../Installer/Resources/' + name, 'utf8'),
    )
  }
})
