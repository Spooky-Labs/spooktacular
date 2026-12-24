import { test, expect, type Page } from '@playwright/test'

const api = 'https://api.github.com/repos/Spooky-Labs/spooktacular'
test.beforeEach(async ({ page }) => {
  await page.route(api + '/releases/latest', (route) => route.abort())
})
const installation = /\/docs\/documentation\/spooktacular\/installation\/$/
const mainNav = (page: Page) => page.getByRole('navigation', { name: 'Main', exact: true })

async function mockClipboard(page: Page) {
  // Browsers expose different clipboard permission APIs. Avoid touching the system clipboard.
  await page.addInitScript(() => {
    let text = ''
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: {
        writeText: async (value: string) => {
          text = value
        },
        readText: async () => text,
      },
    })
  })
}

test('GitHub stars revalidate on reload and show a zero count', async ({ page }) => {
  let requests = 0
  await page.route(api, (route) => {
    requests++
    return route.fulfill({ json: { stargazers_count: requests === 1 ? 0 : 17 } })
  })
  await page.goto('./')
  const counter = mainNav(page).getByRole('link', { name: /Star Spooktacular on GitHub/ })
  await expect(counter).toHaveText('0')
  await expect(counter.locator('svg')).toHaveCount(1)
  await expect(counter).toHaveAttribute('data-slot', 'button')
  await expect(counter).toHaveAttribute('href', 'https://github.com/Spooky-Labs/spooktacular')
  await page.reload()
  await mainNav(page).getByRole('button', { name: 'Docs' }).click()
  await expect(
    page.getByLabel('Documentation links').getByRole('link', { name: /^Installation/ }),
  ).toHaveAttribute('href', installation)
  await expect(counter).toHaveText('17')
  await expect(counter).toHaveAccessibleName('Star Spooktacular on GitHub, 17 stars')
  expect(requests).toBe(2)
})

test('desktop navigation reaches Features, native docs and the homepage', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.goto('./')
  const nav = mainNav(page)
  await expect(nav.getByRole('link', { name: /Star Spooktacular/ })).toBeVisible()
  await expect(nav.getByRole('link', { name: /^Downloads/ })).toHaveAttribute(
    'href',
    /\/downloads\/$/,
  )
  await nav.getByRole('link', { name: 'Features' }).click()
  await expect(page).toHaveURL(/\/features\/$/)
  await nav.getByRole('button', { name: 'Docs' }).click()
  await page
    .getByLabel('Documentation links')
    .getByRole('link', { name: /^Installation/ })
    .click()
  await expect(page.locator('h1')).toContainText('Installation')
  await page.getByRole('link', { name: 'Spooktacular home' }).click()
  await expect(page.locator('#layout')).toBeVisible()
  await nav.getByRole('button', { name: 'Docs' }).click()
  await page
    .getByLabel('Documentation links')
    .getByRole('link', { name: /Command reference/ })
    .click()
  await expect(page.locator('h1')).toContainText('Command reference')
  await page.goto('docs/documentation/spookcore/cli')
  await expect(page.locator('h1')).toContainText('CLI')
  await page.reload()
  await expect(page.locator('h1')).toContainText('CLI')
})

test('Install Spooktacular offers the Homebrew command and the current download on the homepage', async ({
  page,
}) => {
  await page.route(api, (route) => route.abort())
  await mockClipboard(page)
  await page.goto('./')
  const main = page.getByRole('main')
  await expect(main.locator('#demo')).toHaveCount(0)
  await expect(main.getByRole('heading', { name: 'Operational details' })).toHaveCount(0)
  await main.getByRole('link', { name: 'Install Spooktacular', exact: true }).click()
  await expect(page).toHaveURL(/#install$/)
  const install = main.locator('#install')
  await expect(install.getByRole('tab', { name: 'Homebrew' })).toHaveAttribute(
    'aria-selected',
    'true',
  )
  await install.getByRole('button', { name: /Copy brew install/ }).click()
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(
    'brew install --cask spooky-labs/tap/spooktacular',
  )
  await install.getByRole('tab', { name: 'Download', exact: true }).click()
  await expect(install.getByRole('link', { name: 'Download on GitHub' })).toHaveAttribute(
    'href', 'https://github.com/Spooky-Labs/spooktacular/releases/latest',
  )
})

test('Features allows copying the commands shown in each workflow', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await mockClipboard(page)
  await page.goto('features/')
  for (const id of ['clean-builds', 'rollback', 'remote']) {
    const card = page.locator('#' + id)
    const firstCommand = card
      .locator('code')
      .filter({ hasText: /^\s*spook / })
      .first()
    await expect(firstCommand).toBeVisible()
    const command = (await firstCommand.innerText()).trim()
    await card.getByRole('button', { name: 'Copy ' + command, exact: true }).click()
    expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(command)
  }
})

test('Features links to the VM layout and provides operational details', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.goto('features/')
  await expect(page.getByRole('link',{name:'Preview VM layout'})).toHaveAttribute('href', /\/#layout$/)
  const faq = page.getByRole('region', { name: 'Operational details' })
  await faq.getByRole('button', { name: /Can I run this/ }).click()
  const aws = faq.getByRole('link', { name: 'Deploy on AWS' })
  await expect(aws).toBeVisible()
  await expect(aws).toHaveAttribute('href', /\/docs\/documentation\/spooktacular\/aws\/$/)
  await faq.getByRole('link', { name: 'Read docs' }).click()
  await expect(page.locator('h1')).toContainText('Documentation')
})

test('Mobile navigation reaches the preflight tutorial', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.goto('./')
  for (const width of [320, 390, 768, 1024, 1440]) {
    await page.setViewportSize({ width, height: 850 })
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width)
    if (process.env.PREVIEW_SHOTS && [390, 1440].includes(width))
      await page.screenshot({ path: '../build/site-' + width + '.png', fullPage: width === 390 })
  }
  await page.setViewportSize({ width: 390, height: 844 })
  const open = mainNav(page).getByRole('button', { name: 'Open navigation' })
  const mobile = page.getByRole('navigation', { name: 'Mobile navigation' })
  await open.click()
  await expect(mobile.getByRole('link', { name: /^Downloads/ })).toHaveAttribute(
    'href',
    /\/downloads\/$/,
  )
  await expect(mobile.getByRole('link', { name: 'Docs', exact: true })).toBeVisible()
  await expect(mobile.getByRole('link', { name: /^Installation/ })).toHaveAttribute(
    'href',
    installation,
  )
  await mobile.getByRole('link', { name: 'Features' }).click()
  await expect(page).toHaveURL(/\/features\/$/)
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await open.click()
  await mobile.getByRole('link', { name: 'Interactive tutorial', exact: true }).click()
  await expect(page.locator('h1')).toContainText('Operate your first virtual Mac')
  await page.goto('docs/tutorials/spooktacular/firstsession/')
  await expect(page.locator('h1')).toContainText('Check a virtual Mac before a build')
})

test('Theme defaults to the system and restores saved preferences', async ({ page }) => {
  await page.route(api, (route) => route.abort())
  await page.emulateMedia({ colorScheme: 'light' })
  await page.goto('./')
  const root = page.locator('html')
  const toggle = mainNav(page).getByRole('button', { name: 'Toggle theme' })
  await expect(root).toHaveCSS('color-scheme', 'light')
  await page.emulateMedia({ colorScheme: 'dark' })
  await expect(root).toHaveCSS('color-scheme', 'dark')
  await toggle.click()
  await expect(page.getByRole('menu')).toHaveCount(0)
  await expect(root).toHaveCSS('color-scheme', 'light')
  await page.reload()
  await expect(root).toHaveCSS('color-scheme', 'light')
  await page.setViewportSize({ width: 320, height: 820 })
  await page.emulateMedia({ colorScheme: 'light' })
  await toggle.click()
  await expect(root).toHaveCSS('color-scheme', 'dark')
  await page.goto('downloads/')
  await expect(root).toHaveCSS('color-scheme', 'dark')
  await toggle.press('Enter')
  await expect(root).toHaveCSS('color-scheme', 'light')
  await toggle.press('Space')
  await expect(root).toHaveCSS('color-scheme', 'dark')
})

test('branded prompts stay separate from copied commands', async ({
  page,
}) => {
  await page.route(api, (route) => route.abort())
  await mockClipboard(page)
  await page.setViewportSize({ width: 320, height: 740 })
  await page.goto('./')
  const install = page.locator('#install')
  await expect(install).toContainText('spookylabs$ brew install')
  await install.getByRole('button', { name: /Copy brew install/ }).click()
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(
    'brew install --cask spooky-labs/tap/spooktacular',
  )
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
})

test('first boot separates script-only setup from later SSH access', async ({ page }) => {
  await mockClipboard(page)
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.setViewportSize({ width: 375, height: 812 })
  await page.goto('./')
  const intro = page.locator('#first-boot')
  const command = 'spook create build --user-data ./setup.sh --no-remote-login'
  await intro.getByRole('button', { name: 'Copy ' + command }).click()
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(command)
  const scene = intro.locator('[data-scene="stage"]')
  await expect(scene.locator('.staged-guest')).toBeVisible()
  await expect(scene.locator('.staged-guest')).toHaveCSS('animation-name', 'none')
  await expect(scene).toContainText('Public key')
  await expect(scene.locator('.deposit')).toHaveCount(1)
  await intro.getByRole('tab', { name: 'Public key' }).click()
  await expect(intro.getByRole('tabpanel').locator('code').first()).toContainText('--offline-keys')
  await expect(intro.getByRole('tabpanel').locator('code').first()).not.toContainText('--user-data')
  await intro.getByRole('tab', { name: 'Both' }).click()
  await expect(scene.locator('.deposit')).toHaveCount(2)
  await expect(intro.getByRole('tabpanel')).toContainText('--user-data ./setup.sh --ssh-key')
  await expect(intro.getByRole('tabpanel').locator('code').first()).not.toContainText('--no-remote-login')
  await intro.getByRole('link', { name: /Check the script result/ }).click()
  await expect(page).toHaveURL(/features\/#first-boot$/)
  const combined = page.locator('#first-boot')
  await expect(combined).toContainText('--ssh-key ~/.ssh/id_ed25519.pub --offline-keys')
  await expect(combined).toContainText('exit-code')
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true)
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await combined.getByRole('button', { name: /Replay animation/ }).click()
  await expect(combined.locator('.staged-guest')).toHaveCSS('animation-name', 'lift-guest')
})
