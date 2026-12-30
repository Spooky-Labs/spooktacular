import { expect, test } from '@playwright/test'
import { api, installer, desktopInstaller, repository } from '../src/lib/release.mjs'

import metadata from '../src/lib/generated/repository.json' with { type: 'json' }

const version = 'v9.8.7'
const name = 'Spooktacular-9.8.7-macos-arm64.pkg'
const url = repository + '/releases/download/' + version + '/' + name
const tag = repository + '/releases/tag/' + version
const release = {
  tag_name: version,
  published_at: '2026-12-14T23:59:59Z',
  assets: ['', '.sha256'].map((suffix) => ({
    name: name + suffix,
    browser_download_url: url + suffix,
    state: 'uploaded',
    size: suffix ? 101 : 6700000,
    digest: 'sha256:' + 'f'.repeat(64),
  })),
}

test('the site never links an incomplete or mismatched package', () => {
  expect(installer(release)?.url).toBe(url)
  for (const invalid of [
    { ...release, prerelease: true },
    { ...release, draft: true },
    { ...release, tag_name: 'v1.0.0' },
    { ...release, assets: release.assets.slice(0, 1) },
    {
      ...release,
      assets: release.assets.map((a) => ({ ...a, state: 'open' })),
    },
    {
      ...release,
      assets: release.assets.map((a) => ({
        ...a,
        browser_download_url: 'https://example.com/' + a.name,
      })),
    },
  ])
    expect(installer(invalid)).toBeNull()
})

test('version, package, notes, and verification commands follow the same new release', async ({
  page,
}) => {
  await page.route(api, (r) => r.abort())
  await page.route(api + '/releases/latest', (r) => r.fulfill({ json: release }))
  await page.goto('./')
  const nav = page.getByRole('navigation', { name: 'Main', exact: true })
  const destination = nav.getByRole('link', { name: /^Downloads/ })
  await expect(destination).toContainText(version)
  await page.locator('#install').getByRole('tab', { name: 'Download', exact: true }).click()
  await expect(
    page.locator('#install').getByRole('link', { name: 'Download ' + version }),
  ).toHaveAttribute('href', url)
  await destination.click()
  await expect(page).toHaveURL(/\/downloads\/$/)
  await expect(destination).toHaveAttribute('aria-current', 'page')
  const main = page.getByRole('main')
  await expect(main.getByRole('link', { name: 'Download ' + version })).toHaveAttribute('href', url)
  await expect(main.getByRole('link', { name: 'Release notes' })).toHaveAttribute('href', tag)
  await expect(main.getByRole('link', { name: 'Download checksum' })).toHaveAttribute(
    'href',
    url + '.sha256',
  )
  await expect(main.getByRole('link', { name: 'Download ' + version })).toHaveAccessibleName(
    'Download ' + version + ' for macOS on Apple Silicon (.pkg, 6.7 MB)',
  )
  await expect(main.locator('time')).toHaveText('December 14, 2026')
  await main.getByRole('region', { name: 'macOS installer' }).locator('summary').click()
  await expect(main).toContainText('shasum -a 256 -c ' + name + '.sha256')
  await expect(main).toContainText('pkgutil --check-signature ' + name)
  await expect(main).toContainText('f'.repeat(64))
  // Intercept the request before leaving the page. Synthetic attachment responses
  // do not produce a download event consistently in WebKit.
  await page.route(url, (route) => route.fulfill({ status: 204 }))
  const [request] = await Promise.all([
    page.waitForRequest(url),
    main.getByRole('link', { name: 'Download ' + version }).click(),
  ])
  expect(request.method()).toBe('GET')
  expect(request.isNavigationRequest()).toBe(true)
})

test('static downloads use a single release or GitHub without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const page = await browser.newPage({ baseURL, javaScriptEnabled: false })
  try {
    await page.goto('downloads/')
    const main = page.getByRole('main')
    await expect(main.getByText(/brew install --cask/)).toBeVisible()
    await main.getByRole('region', { name: 'macOS installer' }).locator('summary').click()
    await expect(main.getByText(/sudo .*service-control configure/)).toBeVisible()
    await expect(main.getByRole('button', { name: /^Copy / })).toHaveCount(0)
    const snapshot = metadata.snapshot as ReturnType<typeof installer>
    if (snapshot) {
      await expect(main.getByText('pkgutil --check-signature ' + snapshot.name)).toBeVisible()
      await expect(
        main.getByRole('link', { name: 'Download ' + snapshot.version }),
      ).toHaveAttribute('href', snapshot.url)
      await expect(main.getByRole('link', { name: 'Download checksum' })).toHaveAttribute(
        'href',
        snapshot.checksum,
      )
      await expect(main.getByRole('link', { name: 'Release notes' })).toHaveAttribute(
        'href',
        snapshot.notes,
      )
    } else {
      await expect(main.getByRole('link', { name: 'Download on GitHub' })).toHaveAttribute(
        'href',
        repository + '/releases/latest',
      )
      await expect(main.locator('a[href*="/releases/download/"][href*=".pkg"]')).toHaveCount(0)
      await main.getByRole('link', { name: 'verification guide' }).click()
      await expect(page).toHaveURL(/installation\/#download$/)
      await expect(page.locator('h2:target')).toHaveText('Download')
      await expect(page.getByText(/pkgutil --check-signature/)).toBeVisible()
    }
  } finally {
    await page.close()
  }
})

test('an incomplete latest release clears stale versioned links', async ({ page }) => {
  await page.route(api, (r) => r.abort())
  await page.route(api + '/releases/latest', (r) =>
    r.fulfill({ json: { ...release, assets: release.assets.slice(0, 1) } }),
  )
  await page.goto('downloads/')
  const main = page.getByRole('main')
  for (const name of ['Download on GitHub', 'Release notes'])
    await expect(main.getByRole('link', { name })).toHaveAttribute(
      'href',
      repository + '/releases/latest',
    )
  await expect(main.locator('a[href*="/releases/download/"][href*=".pkg"]')).toHaveCount(0)
  await expect(main.locator('code').filter({ hasText: /pkgutil --check-signature/ })).toHaveCount(0)
})

test('the installation guide leads to first boot and back to Downloads', async ({ page }) => {
  await page.route('https://api.github.com/**', (route) => route.abort())
  await page.goto('downloads/')
  const main = page.getByRole('main')
  await expect(main.getByRole('link', { name: 'Download on GitHub' })).toHaveAttribute(
    'href',
    repository + '/releases/latest',
  )
  await expect(main.getByRole('link', { name: 'Download checksum' })).toHaveCount(0)
  await main.getByRole('link', { name: 'Installation and upgrades' }).click()
  await expect(page.getByRole('heading', { name: 'Installation', level: 1 })).toBeVisible()
  for (const title of [
    'Homebrew',
    'Download',
    'Verify the host',
    'Start your first VM',
    'Upgrade an existing installation',
  ])
    await expect(page.getByRole('heading', { name: title, exact: true, level: 2 })).toBeVisible()
  await expect(page.locator('body')).toContainText('service-control configure')
  await page
    .getByRole('navigation', { name: 'Footer', exact: true })
    .getByRole('link', { name: 'Downloads' })
    .click()
  await expect(page).toHaveURL(/\/downloads\/$/)
  await expect(page.getByRole('main').getByRole('heading', { level: 1 })).toContainText(
    'Spooktacular',
  )
})

test('direct page loads have unique metadata, anchor links and no horizontal scrolling', async ({
  page,
}) => {
  await page.route('https://api.github.com/**', (r) => r.abort())
  for (const route of ['features/', 'downloads/', 'license/']) {
    await page.goto(route)
    await expect(page).toHaveTitle(
      route === 'features/'
        ? 'Features — Spooktacular'
        : route === 'license/'
          ? 'MIT License — Spooktacular'
          : 'Downloads — Spooktacular',
    )
    await expect(page.locator('link[rel=canonical]')).toHaveAttribute(
      'href',
      'https://spooktacular.io/' + route,
    )
    await page.evaluate(() => document.fonts.ready)
    for (const width of [320, 375, 768, 850, 1024, 1440]) {
      await page.setViewportSize({ width, height: 850 })
      expect(
        await page.evaluate(() => document.documentElement.scrollWidth),
        route + ' at ' + width,
      ).toBe(width)
    }
    const footer = page.getByRole('navigation', {
      name: 'Footer',
      exact: true,
    })
    await expect(footer.getByRole('link', { name: 'Installation' })).toBeVisible()
    await footer.getByRole('link', { name: 'Press kit' }).click()
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Press kit')
  }
})

test('Homebrew is first and direct setup is clearly separated on mobile', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  await page.setViewportSize({ width: 375, height: 740 })
  await page.goto('downloads/')
  const main = page.getByRole('main')
  const brew = main.getByRole('region', { name: 'Homebrew' })
  await expect(brew.getByRole('button', { name: /Copy brew install/ })).toBeInViewport()
  await expect(brew).toContainText('No signup required')
  await expect(brew).not.toContainText('sudo')
  await expect(main.getByRole('heading', { level: 2 }).first()).toHaveText('CLI & service')
  await expect(main).not.toContainText('register your account')
  const pkg = main.getByRole('region', { name: 'macOS installer' })
  const details = pkg.locator('summary')
  await details.press('Enter')
  await expect(pkg.getByText(/sudo .*service-control configure/)).toBeVisible()
  for (const width of [320, 390, 768, 1280]) {
    await page.setViewportSize({ width, height: 820 })
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width)
  }
  await main.getByRole('link', { name: 'Upgrading?' }).click()
  await expect(main.getByRole('heading', { name: 'Upgrade Spooktacular' })).toBeInViewport()
})

test('only a published Desktop beta with both matching attachments can be offered', () => {
  const tag = 'desktop-v1.0.0-beta.99'
  const name = 'Spooktacular-Desktop-1.0.0-beta.99-macos-arm64.dmg'
  const url = repository + '/releases/download/' + tag + '/' + name
  const beta = {
    ...release,
    tag_name: tag,
    draft: false,
    prerelease: true,
    assets: release.assets.map((a, i) => ({
      ...a,
      name: name + (i ? '.sha256' : ''),
      browser_download_url: url + (i ? '.sha256' : ''),
    })),
  }
  expect(desktopInstaller(beta)).toMatchObject({
    url,
    checksum: url + '.sha256',
    version: '1.0.0-beta.99',
  })
  expect(installer(beta)).toBeNull()
  for (const change of [
    { draft: true },
    { prerelease: false },
    { tag_name: 'desktop-v1.0.0-beta.98' },
    { assets: beta.assets.slice(0, 1) },
    { assets: beta.assets.map((a) => ({ ...a, digest: null })) },
    {
      assets: [
        beta.assets[0],
        { ...beta.assets[1], browser_download_url: 'https://example.org/beta.sha256' },
      ],
    },
  ])
    expect(desktopInstaller({ ...beta, ...change })).toBeNull()
})

test('the product pages and hub offer identical public artifacts without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const p = await browser.newPage({ baseURL, javaScriptEnabled: false })
  const beta = metadata.desktop as ReturnType<typeof desktopInstaller>
  for (const route of ['downloads/', 'desktop/', 'server/']) {
    await p.goto(route)
    const main = p.getByRole('main')
    if (route !== 'desktop/') {
      await expect(
        main.getByText('docker pull ghcr.io/spooky-labs/spooktacular-server:v0.3.0', {
          exact: true,
        }),
      ).toBeVisible()
    }
    if (route !== 'server/') {
      if (beta) {
        await expect(main.getByRole('link', { name: /Download for Mac/ })).toHaveAttribute(
          'href',
          beta.url,
        )
        await expect(main.locator('a[href$=".dmg.sha256"]')).toHaveAttribute('href', beta.checksum)
      } else {
        await expect(main.getByRole('link', { name: 'Find Desktop on GitHub' })).toBeVisible()
      }
    }
  }
  await p.close()
})
