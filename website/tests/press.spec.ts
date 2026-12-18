import { test, expect } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { layouts, product } from '../src/lib/press.mjs'

test('company footer leads to the press kit and each logo format downloads', async ({ page }) => {
  await page.route('https://api.github.com/**', (route) => route.abort())
  await page.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', {
      value: { writeText: async (text: string) => sessionStorage.setItem('clipboard', text) },
    })
  })
  await page.goto('docs/')
  const footer = page.locator('footer').last()
  await expect(footer.getByRole('link', { name: 'Spooky Labs Inc.' })).toHaveAttribute(
    'href',
    'https://spookylabs.ai/',
  )
  await footer.getByRole('link', { name: 'Press kit' }).click()
  await expect(page.getByRole('heading', { name: 'Press kit' })).toBeVisible()
  for (const layout of Object.values(layouts)) {
    await page.getByRole('tab', { name: layout }).click()
    const active = page.getByRole('tabpanel')
    const logos = active.locator('img')
    await expect(logos).toHaveCount(4)
    await logos.evaluateAll((nodes) =>
      Promise.all(nodes.map((node) => (node as HTMLImageElement).decode())),
    )
    const links = active.locator('a[download]')
    await expect(links).toHaveCount(8)
    for (const href of await links.evaluateAll((nodes) =>
      nodes.map((a) => (a as HTMLAnchorElement).href),
    )) {
      const file = readFileSync('build/press-kit/' + new URL(href).pathname.split('/').pop())
      expect(file.length).toBeGreaterThan(100)
    }
  }
  await page.getByRole('button', { name: 'Copy Spooktacular overview' }).click()
  await expect(page.getByRole('status')).toHaveText('Copied to clipboard.')
  expect(await page.evaluate(() => sessionStorage.getItem('clipboard'))).toBe(product)
  for (const format of ['zip', 'pdf', 'mp4']) {
    const link = page.locator('main a[href$=".' + format + '"]')
    const res = await page.request.get((await link.getAttribute('href')) as string)
    expect(res.ok()).toBeTruthy()
    expect((await res.body()).length).toBeGreaterThan(10000)
  }
})

test('the product tile follows theme changes and fits a narrow header', async ({ page }) => {
  await page.route('https://api.github.com/**', (route) => route.abort())
  await page.setViewportSize({ width: 320, height: 760 })
  await page.emulateMedia({ colorScheme: 'light' })
  await page.goto('press/')
  const logo = page.locator('header img').first()
  await expect(logo).toHaveAttribute('src', /spooktacular-mark-black\.svg$/)
  await expect(logo).toHaveCSS('filter', 'none')
  await page.getByRole('button', { name: 'Toggle theme' }).click()
  await expect(logo).toHaveCSS('filter', 'invert(1)')
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
})
