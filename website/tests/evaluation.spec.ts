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

const steps = [
  { command: 'spook exec dev -- sw_vers -productVersion', output: '27.1' },
  { command: 'spook exec build -- sw_vers -productVersion', output: '27.0' },
  {
    command: 'spook exec build -- swift test --package-path App',
    output: '✔ Test run with 24 tests passed after 1.3 seconds.',
  },
]

test('the diagram passes the paused guest to the CLI and its keyboard controls', async ({
  page,
}) => {
  await openPage(page)
  const cli = page.getByRole('main').getByRole('link', { name: 'Try the CLI' })
  await expect(cli).toHaveAttribute('href', /\/features\/#demo$/)
  await page.getByRole('button', { name: 'Pause dev in demo' }).click()
  await expect(page.getByRole('button', { name: 'Resume dev in demo' })).toBeVisible()
  await cli.click()
  await expect(page).toHaveURL(/\/features\/(?:\?[^#]+)?#demo$/)
  const demo = page.locator('#demo')
  const log = demo.getByRole('region', { name: 'Terminal history' })
  await expect(demo.getByRole('tabpanel', { name: 'dev' })).toContainText('paused')
  await demo.getByRole('button', { name: 'spook exec dev -- hostname' }).click()
  await expect(log).toContainText('Run spook resume dev first.')
  await demo.getByRole('tab', { name: 'dev' }).press('ArrowRight')
  await expect(demo.getByRole('tabpanel', { name: 'build' })).toContainText('192.168.64.10')
  await demo.getByRole('button', { name: 'spook exec build -- hostname' }).click()
  await expect(log).toContainText('build.local')
  await demo.getByRole('button', { name: 'spook network list' }).click()
  await expect(log).toContainText('192.168.65.0/24')
  const command = demo.getByRole('textbox', { name: /simulated spook command/ })
  for (const text of ['spook create ci', 'spook run ci']) {
    await command.fill(text)
    await command.press('Enter')
  }
  await expect(log).toContainText('Two virtual Macs are already active')
  await command.press('ArrowUp')
  await expect(command).toHaveValue('spook run ci')
  await command.press('Escape')
  await expect(command).toHaveValue('')
  for (const text of ['spook resume dev', 'spook stop dev', 'spook run ci', 'spook ps -a']) {
    await command.fill(text)
    await command.press('Enter')
  }
  await expect(log).toContainText('Started ci (192.168.66.10)')
  await expect(demo.getByRole('button', { name: 'spook run dev' })).toBeVisible()
  await expect(log).toContainText('stopped')
  await demo.getByRole('button', { name: 'Reset demo' }).click()
  await expect(demo.getByRole('button', { name: 'spook pause dev' })).toBeVisible()
  await expect(log).not.toContainText('192.168.66.10')
})

test('the CLI reproduces both macOS checks and the Swift test run', async ({ page }) => {
  await openPage(page, 'features/')
  const demo = page.locator('#demo')
  const input = demo.getByRole('textbox', { name: /simulated spook command/ })
  const log = demo.getByRole('region', { name: 'Terminal history' })
  for (const { command, output } of steps) {
    await input.fill(command)
    await input.press('Enter')
    await expect(log.locator(':scope > div').last()).toHaveText(output)
  }
})

test('terminal input stays local, is rendered literally and has bounded history', async ({
  page,
}) => {
  await openPage(page, 'features/')
  const requests: string[] = []
  page.on('request', (r) => requests.push(r.url()))
  const log = page.getByRole('region', { name: 'Terminal history' })
  const field = page.getByRole('textbox', { name: /simulated spook command/ })
  const text = '<img src="/invalid"> demo'
  await field.fill(text)
  await field.press('Enter')
  await expect(log).toContainText(text)
  await expect(log.locator('img')).toHaveCount(0)
  for (let i = 0; i < 32; i++) {
    await field.fill('spook ip dev')
    await field.press('Enter')
  }
  await expect(log).not.toContainText(text)
  await expect(log.locator(':scope > div')).toHaveCount(60)
  await field.press('Control+l')
  await expect(log).toBeEmpty()
  expect(requests).toEqual([])
})

async function openWalkthrough(page: Page) {
  await page.clock.install({ time: new Date('2026-01-01T12:00:00Z') })
  await openPage(page)
  await page.clock.pauseAt(new Date('2026-01-01T12:01:00Z'))
  const section = page.locator('#walkthrough')
  const terminal = section.locator('#walkthrough-terminal')
  const control = (name: string) => section.getByRole('button', { name, exact: true })
  return { terminal, control }
}

test('keyboard controls pause, resume, replay and finish the local CI walkthrough', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  const { terminal, control } = await openWalkthrough(page)
  const status = terminal.getByRole('status')
  const result = '24 tests passed on build with macOS 27.0.'
  const guests = terminal.getByRole('table', { name: 'Running guests' })
  await expect(status).toHaveText(result)
  await expect(guests).toBeVisible()
  for (const { command, output } of steps) {
    await expect(terminal.getByText(command, { exact: true })).toBeVisible()
    await expect(terminal.getByText(output, { exact: true })).toBeVisible()
  }

  const requests: string[] = []
  page.on('request', (r) => requests.push(r.url()))
  await control('Replay').press('Enter')
  await expect(terminal.getByText('spook ps', { exact: true })).toBeVisible()
  await expect(guests).toBeHidden()
  await page.clock.runFor(1000)
  await expect(guests).toBeVisible()
  await control('Pause').press('Space')
  await page.clock.runFor(6000)
  await expect(status).toContainText('Paused')
  await expect(terminal.getByText(steps[0].command)).toBeHidden()

  await control('Resume').press('Enter')
  for (const { command, output } of steps) {
    await page.clock.runFor(1000)
    await expect(terminal.getByText(command, { exact: true })).toBeVisible()
    await expect(terminal.getByText(output, { exact: true })).toBeHidden()
    await page.clock.runFor(1000)
    await expect(terminal.getByText(output, { exact: true })).toBeVisible()
  }
  await expect(status).toHaveText(result)
  await control('Replay').press('Enter')
  await control('Finish').press('Enter')
  await expect(status).toHaveText(result)
  await expect(control('Replay')).toBeFocused()
  expect(requests).toEqual([])
})

test('reduced motion waits for a keyboard step before revealing each command', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  const { terminal, control } = await openWalkthrough(page)
  await control('Replay').press('Enter')
  await expect(terminal.getByRole('table', { name: 'Running guests' })).toBeVisible()
  for (const { command, output } of steps) {
    await page.clock.runFor(6000)
    await expect(terminal.getByText(command, { exact: true })).toBeHidden()
    await control('Next step').press('Space')
    await expect(terminal.getByText(command, { exact: true })).toBeVisible()
    await expect(terminal.getByText(output, { exact: true })).toBeVisible()
  }
  await expect(control('Replay')).toBeFocused()
  await expect(terminal.getByRole('status')).toContainText('24 tests passed on build')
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

test('both guest buttons fit with two paused machines at phone and tablet widths', async ({
  page,
}) => {
  await openPage(page)
  await page.getByRole('button', { name: 'Pause dev in demo' }).click()
  await page.getByRole('button', { name: 'Pause build in demo' }).click()
  for (const width of [320, 360, 390, 430, 768, 849, 850, 899, 900, 1024, 1440]) {
    await page.setViewportSize({ width, height: 812 })
    await page.evaluate(() => document.fonts.ready)
    const a = await page.getByRole('button', { name: 'Resume dev in demo' }).boundingBox()
    const b = await page.getByRole('button', { name: 'Resume build in demo' }).boundingBox()
    expect(a!.x + a!.width).toBeLessThan(b!.x)
    expect(b!.x + b!.width).toBeLessThan(width)
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width)
  }
})

test('the docs menu, environment schema and llms.txt serve their static content', async ({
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
    const html=await result.text()
    expect(html,href).toContain('id="main"')
    expect(html,href).toContain('<article')
    expect(html,href).not.toContain('id="app-mount"')
  }
  const schema = await request.get('schemas/environment-v1.schema.json')
  expect(await schema.json()).toHaveProperty('$schema')
  expect(await (await request.get('llms.txt')).text()).toContain('Spooktacular')
})

test.describe('mobile diagram', () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true })

  test('tapping a guest keeps the page in place and selects it in the CLI', async ({ page }) => {
    await openPage(page)
    const pause = page.getByRole('button', { name: 'Pause build in demo' })
    await expect(pause).toBeInViewport({ ratio: 1 })
    await pause.tap()
    await expect(page.getByRole('button', { name: 'Resume build in demo' })).toBeVisible()
    expect(await page.evaluate(() => scrollY)).toBe(0)
    await page.getByRole('main').getByRole('link', { name: 'Try the CLI' }).tap()
    await expect(page.locator('#console-title')).toBeInViewport()
    const demo = page.locator('#demo')
    await expect(demo.getByRole('tab', { name: 'build' })).toHaveAttribute('aria-selected', 'true')
    await demo.getByRole('button', { name: 'spook resume build' }).tap()
    await expect(demo.getByRole('button', { name: 'spook pause build' })).toBeVisible()
    await expect(demo.getByRole('region', { name: 'Terminal history' })).toContainText(
      'Resumed build.',
    )
  })
})

test('prerendered page exposes walkthrough, install command, source and docs without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const p = await browser.newPage({ javaScriptEnabled: false, baseURL })
  try {
    await p.goto('./')
    await expect(p.getByRole('heading', { level: 1 })).toContainText('macOS VMs')
    await expect(p.getByRole('link', { name: /Star Spooktacular/ })).toBeVisible()
    await p.getByRole('main').getByRole('link', { name: 'Get started' }).click()
    await expect(
      p.locator('#install code').filter({ hasText: 'brew install --cask' }),
    ).toBeVisible()
    await expect(p.locator('#walkthrough-terminal').getByRole('status')).toContainText(
      '24 tests passed on build',
    )
    await expect(
      p.getByRole('navigation', { name: 'Footer' }).getByRole('link', { name: 'Installation' }),
    ).toHaveAttribute('href', /\/docs\/documentation\/spooktacular\/installation\/$/)
    await p.getByRole('main').getByRole('link', { name: 'Try the CLI' }).click()
    await expect(p).toHaveURL(/\/features\/#demo$/)
    await expect(p.locator('#demo')).toBeVisible()
    await expect(p.getByRole('main').getByRole('link', { name: 'Read docs' })).toHaveAttribute(
      'href',
      /\/docs\/$/,
    )
  } finally {
    await p.close()
  }
})
