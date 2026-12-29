import { test, expect } from '@playwright/test'

test.beforeEach(async ({ page }) => {
  await page.route('https://api.github.com/**', (route) => route.abort())
  await page.emulateMedia({ reducedMotion: 'reduce' })
})

test('Server explains capacity and rejects a group that will not fit', async ({ page }) => {
  await page.goto('./')
  await page
    .getByRole('navigation', { name: 'Main', exact: true })
    .getByRole('link', { name: 'Server', exact: true })
    .click()
  await expect(page.locator('h1')).toContainText('Spooktacular Server')
  const panel = page.getByRole('tabpanel')
  await expect(panel).toContainText('two on Birch')
  const three = page.getByRole('tab', { name: '3', exact: true })
  await expect(three).toBeEnabled()
  await three.press('ArrowRight')
  await expect(panel).toContainText('refuse the entire group')
  await expect(panel.locator('.wire')).toHaveCount(1)
  await page.getByRole('tab', { name: '1', exact: true }).click()
  await expect(panel).toContainText('Alder takes the VM')
  await page.getByRole('link', { name: 'Set up Server', exact: true }).click()
  await expect(page.locator('article')).toContainText('spook connect status --json')
  await page
    .locator('article')
    .getByRole('link', { name: 'Connect Desktop', exact: true })
    .first()
    .click()
  await expect(page.locator('article')).toContainText('Add Server')
})

test('Desktop links to launch guidance from mobile and reports a paused Mac with a running VM', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 790 })
  await page.goto('downloads/')
  await page.getByRole('button', { name: 'Open navigation' }).click()
  await page
    .getByRole('navigation', { name: 'Mobile navigation' })
    .getByRole('link', { name: 'Desktop', exact: true })
    .click()
  await expect(page.locator('main')).toContainText('Signed and notarized')
  const panel = page.getByRole('tabpanel')
  await expect(panel).toContainText('Stopped')
  await page.getByRole('tab', { name: 'Hemlock' }).click()
  await expect(panel).toContainText('No VMs on this Mac')
  await page.getByRole('tab', { name: 'Spruce' }).click()
  await expect(panel).toContainText('Scheduling paused')
  await expect(panel).toContainText('1 running')
  await page.getByRole('link', { name: 'Preview your first launch' }).click()
  await expect(page.locator('article')).toContainText('[[machines]]')
  await expect(page.locator('article')).toContainText('profile: mac-ci')
})

test('the handbook indexes launch placement and both products', async ({ page }) => {
  await page.goto('docs/')
  await page.getByRole('searchbox').fill('Review placement')
  await page.locator('#matches a').filter({ hasText: 'Review placement' }).first().click()
  await expect(page).toHaveURL(/launchtemplates\/#review-placement/i)
  await expect(page.locator('h2:target')).toContainText('Review placement')
  const nav = page.getByRole('navigation', { name: 'Handbook', exact: true }).first()
  await expect(nav.getByRole('link', { name: 'Use Desktop' })).toHaveAttribute(
    'href',
    /\/desktop\/$/,
  )
  await expect(nav.getByRole('link', { name: 'Set up Server' })).toHaveAttribute(
    'href',
    /\/server\/$/,
  )
})

test('product access and guidance survive a narrow screen without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const p = await browser.newPage({
    baseURL,
    javaScriptEnabled: false,
    viewport: { width: 320, height: 720 },
  })
  for (const path of ['server', 'desktop']) {
    await p.goto(path + '/')
    await expect(p.locator('main')).toContainText(
      path === 'server' ? 'docker pull ghcr.io/' : 'Apple Silicon',
    )
    const broken = await p
      .locator('main svg.mini-art')
      .evaluateAll((figures) =>
        figures
          .flatMap((figure) =>
            Array.from(figure.querySelectorAll('use'), (use) => use.getAttribute('href')!),
          )
          .filter((id) => document.querySelectorAll(id).length !== 1),
      )
    expect(broken).toEqual([])
    await expect(
      p.getByRole('link', {
        name: path === 'server' ? 'Set up Server' : 'Installation guide',
        exact: true,
      }),
    ).toHaveAttribute('href', new RegExp('/docs/documentation/spooktacular/' + path + '/$'))
    expect(await p.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320)
  }
  await p.close()
})
