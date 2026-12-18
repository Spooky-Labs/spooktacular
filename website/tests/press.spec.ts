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
  for (const [tag, name] of [
    ['header', 'Spooktacular'],
    ['footer', 'Spooky Labs'],
  ]) {
    const brand = page.locator(tag + ' a > .brand')
    await expect(brand).toHaveText(name)
    await expect(brand.locator('img')).toHaveAttribute('alt', '')
    await expect(brand.locator('span')).toHaveText(name)
    expect(await brand.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBeTruthy()
  }
  const logo = page.locator('header img').first()
  await expect(logo).toHaveAttribute('src', /spooktacular-mark-black\.svg$/)
  await expect(logo).toHaveCSS('filter', 'none')
  await page.getByRole('button', { name: 'Toggle theme' }).click()
  await expect(logo).toHaveCSS('filter', 'invert(1)')
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
})

test('horizontal marks align with capital letters and stacked marks retain their proportions', async ({
  page,
}) => {
  for (const id of ['spooktacular', 'spooky-labs']) {
    for (const layout of ['horizontal', 'stacked']) {
      const source = readFileSync(`build/press-kit/${id}-${layout}-black.svg`, 'utf8')
      await page.setContent(source)
      const sizes = await page.locator('svg').evaluate((svg) => {
        const symbol = svg.firstElementChild!.getBoundingClientRect()
        const text = svg.lastElementChild!.getBoundingClientRect()
        return { symbol: symbol.height, text: text.height, offset: Math.abs(symbol.top - text.top) }
      })
      if (layout === 'horizontal') {
        expect(sizes.symbol).toBeCloseTo(61, 0)
        expect(sizes.text).toBeGreaterThan(sizes.symbol)
        expect(sizes.offset).toBeLessThan(1)
      } else {
        expect(sizes.symbol).toBeGreaterThan(100)
        expect(sizes.text).toBeCloseTo(sizes.symbol, 1)
      }
    }
  }
})
