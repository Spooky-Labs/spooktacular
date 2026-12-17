import { test, expect } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { api, repository } from '../src/lib/release.mjs'

const license = readFileSync('../LICENSE', 'utf8').replace(/\s+/g, ' ').trim()

test('footer credits and license work across the site and DocC', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  for (const route of [
    './',
    'features/',
    'downloads/',
    'docs/documentation/spooktacular/installation/',
  ]) {
    await page.goto(route)
    const footer = page.locator('footer, .spookfoot').filter({ hasText: 'Cascadia' }).last()
    await expect(footer).toContainText('© 2026 Spooky Labs Inc.')
    await expect(footer).toContainText('Made with 🌲🌲🌲 in Cascadia')
    await expect(footer.getByRole('link', { name: 'SpookyLabs.ai' })).toHaveAttribute(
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
