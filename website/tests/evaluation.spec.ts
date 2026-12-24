import { expect, test, type Page } from '@playwright/test'

test.beforeEach(async ({ page }) => {
  await page.route('https://api.github.com/**', (r) =>
    r.fulfill({ json: { stargazers_count: 1234 } }),
  )
})

async function openPage(page: Page, path = './') {
  await page.goto(path)
  const nav = page.getByRole('navigation', { name: 'Main', exact: true })
  await expect(nav.getByRole('link', { name: /Star Spooktacular/ })).toContainText('1,234')
  await page.evaluate(() => document.fonts.ready)
}

test('dragging in either direction places the two guests on independent paths', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await openPage(page)
  const slider = page.getByRole('slider', { name: 'VM animation' })
  const wireframes = page.locator('#layout .vm')
  const track = (await page.locator('[data-slot=slider-track]').boundingBox())!
  await slider.press('Home')
  await expect(slider).toHaveAttribute('aria-valuetext', 'Mac mini only')
  const origin = await wireframes.first().getAttribute('transform')
  await page.mouse.move(track.x + 2, track.y + 2)
  await page.mouse.down()
  for (const fraction of [0.25, 0.5, 0.75, 0.5, 0.25, 0]) {
    await page.mouse.move(track.x + track.width * fraction, track.y + 2, { steps: 5 })
    // WebKit rounds pointer coordinates to whole CSS pixels.
    const step = Number(await slider.getAttribute('aria-valuenow'))
    expect(Math.abs(step - fraction * 200)).toBeLessThanOrEqual(1)
    const getX = async (i: number) =>
      wireframes.nth(i).evaluate((el) => (el as SVGGElement).transform.baseVal.getItem(0).matrix.e)
    if (fraction === 0.25) {
      expect(await getX(0)).toBeGreaterThan(159)
      expect(await getX(0)).toBeLessThan(335)
    }
    if (fraction >= 0.5) expect(await getX(0)).toBe(159)
    if (fraction === 0.75) {
      expect(await getX(1)).toBeGreaterThan(335)
      expect(await getX(1)).toBeLessThan(511)
    } else expect(await getX(1)).toBe(335)
  }
  await page.mouse.up()
  await expect(wireframes.first()).toHaveAttribute('transform', origin!)
  await slider.press('ArrowRight')
  await expect(slider).toHaveAttribute('aria-valuenow', '1')
  await slider.press('End')
  await expect(slider).toHaveAttribute('aria-valuetext', 'Two VMs')
})

test('the introduction can be paused and scrubbing takes over playback', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await openPage(page)
  const slider = page.getByRole('slider')
  await page.getByRole('button', { name: 'Pause VM animation' }).click()
  await slider.press('Home')
  await page.getByRole('button', { name: 'Play VM animation' }).click()
  await expect
    .poll(async () => Number(await slider.getAttribute('aria-valuenow')))
    .toBeGreaterThan(1)
  await slider.press('End')
  await expect(page.getByRole('button', { name: 'Replay VM animation' })).toBeVisible()
  await slider.press('ArrowLeft')
  await page.evaluate(
    () => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve))),
  )
  await expect(slider).toHaveAttribute('aria-valuenow', '199')
})

test.describe('VM preview on touch screens', () => {
  test.use({ viewport: { width: 360, height: 740 }, hasTouch: true, reducedMotion: 'reduce' })
  test('editing one guest validates its subnet and disk and keeps both guests independent', async ({
    page,
  }) => {
    await openPage(page)
    const diagram = page.locator('#layout')
    await diagram.getByRole('button', { name: '1 VM', exact: true }).tap()
    await expect(page.getByRole('button', { name: 'Edit build preview' })).toHaveCount(0)
    await page.getByRole('button', { name: 'Edit dev preview' }).tap()
    const ip = page.getByLabel('Example IP address')
    const disk = page.getByLabel('Disk capacity (GiB)')
    await ip.fill('192.168.64.10')
    await expect(page.getByText(/already uses this subnet/)).toBeVisible()
    await ip.fill('192.168.65.12')
    await expect(ip).toHaveAttribute('aria-invalid', 'true')
    await ip.fill('10.231.100.10')
    await disk.fill('0')
    const update = page.getByRole('button', { name: 'Update preview' })
    await expect(update).toBeDisabled()
    await disk.fill('256')
    await update.tap()
    await expect(diagram.locator('.captions')).toContainText('10.231.100.10')
    await expect(diagram.locator('.captions')).toContainText('256 GiB')
    await diagram.getByRole('button', { name: 'Host only' }).tap()
    await diagram.getByRole('button', { name: '2 VMs' }).tap()
    await page.getByRole('button', { name: 'Edit build preview' }).tap()
    await expect(ip).toHaveValue('192.168.64.10')
    await expect(disk).toHaveValue('64')
    await page.getByRole('button', { name: 'Cancel' }).tap()
    await page.getByRole('button', { name: 'Edit dev preview' }).tap()
    await expect(disk).toHaveValue('256')
    await expect(ip).toHaveValue('10.231.100.10')
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(360)
  })
})

test('failed clipboard keeps the command accessible until switching tabs', async ({ page }) => {
  await openPage(page)
  const install = page.locator('#install')
  await page.evaluate(() => {
    Object.defineProperty(navigator, 'clipboard', { value: undefined, configurable: true })
  })
  await install.getByRole('button', { name: /Copy brew install/ }).click()
  await expect(install.getByRole('alert')).toContainText('Clipboard unavailable')
  await expect(
    install.getByText('brew install --cask spooky-labs/tap/spooktacular', { exact: true }),
  ).toBeVisible()
  await install.getByRole('tab', { name: 'Download', exact: true }).click()
  await expect(install.getByRole('alert')).toHaveCount(0)
})

test('the docs menu, runner guide and llms.txt serve their static content', async ({
  page,
  request,
}) => {
  await openPage(page, 'features/')
  await page.getByRole('navigation', { name: 'Main' }).getByRole('button', { name: 'Docs' }).click()
  const links = page.getByLabel('Documentation links').getByRole('link')
  await expect(links.first()).toBeVisible()
  const hrefs = await links.evaluateAll((anchors) =>
    anchors.map((a) => (a as HTMLAnchorElement).href),
  )
  expect(hrefs.length).toBeGreaterThanOrEqual(7)
  for (const href of hrefs) {
    expect(new URL(href).pathname).toContain('/docs/')
    const result = await request.get(href)
    expect(result.status(), href).toBe(200)
    const html = await result.text()
    expect(html, href).toContain('id="main"')
    expect(html, href).toContain('<article')
    expect(html, href).not.toContain('id="app-mount"')
  }
  const guide = await request.get('docs/documentation/spooktacular/environments/')
  const html = await guide.text()
  expect(html).toContain('SPOOK_GUEST_USER')
  for (const name of ['github', 'gitlab']) expect(html).toContain('examples/' + name + '-runner.sh')
  expect(await (await request.get('llms.txt')).text()).toContain('Spooktacular')
})

test('prerendered page exposes the two guest layout, install command, source and docs without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const p = await browser.newPage({ javaScriptEnabled: false, baseURL })
  try {
    await p.goto('./')
    await expect(p.getByRole('heading', { level: 1 })).toContainText('macOS VMs')
    await expect(p.getByRole('link', { name: /Star Spooktacular/ })).toBeVisible()
    await p.getByRole('main').getByRole('link', { name: 'Install Spooktacular', exact: true }).click()
    await expect(
      p.locator('#install code').filter({ hasText: 'brew install --cask' }),
    ).toBeVisible()
    await expect(p.locator('#layout')).toContainText('192.168.65.10')
    await expect(
      p.getByRole('navigation', { name: 'Footer' }).getByRole('link', { name: 'Installation' }),
    ).toHaveAttribute('href', /\/docs\/documentation\/spooktacular\/installation\/$/)
    await p.getByRole('main').getByRole('link', { name: 'Features', exact: true }).click()
    await expect(p.getByRole('main').getByRole('link', { name: 'Read docs' })).toHaveAttribute(
      'href',
      /\/docs\/$/,
    )
  } finally {
    await p.close()
  }
})
