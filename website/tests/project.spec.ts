import { test, expect } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { api, repository } from '../src/lib/release.mjs'

test.beforeEach(async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
})

test('Roadmap follows main and safely renders tasks, Markdown and repository links', async ({
  page,
}) => {
  await page.route(api + '/contents/ROADMAP.md?ref=main', (route) => {
    expect(route.request().headers().accept).toBe('application/vnd.github.raw+json')
    return route.fulfill({
      contentType: 'text/plain',
      body: [
        '# Spooktacular roadmap',
        '',
        '## Live priorities',
        '',
        '- [x] **Published** [guide](docs/guide.md#go)',
        '- [ ] Next [unsafe](javascript:alert(1))',
        '',
        '<img src=x onerror="alert(1)">',
      ].join('\n'),
    })
  })
  await page.goto('./')
  await page.locator('nav').getByRole('link', { name: 'Roadmap', exact: true }).first().click()
  const section = page.locator('#live-priorities')
  await expect(section.locator('li')).toHaveCount(2)
  await expect(section.locator('li').first()).toContainText('Completed.')
  await expect(section.locator('li').last()).toContainText('Open.')
  await expect(section.getByText('guide')).toHaveAttribute(
    'href',
    repository + '/blob/main/docs/guide.md#go',
  )
  await expect(section.locator('img, script, a[href^="javascript:"]')).toHaveCount(0)
})

test('Changelog retries after an outage and shows only public releases in publication order', async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 760 })
  await page.goto('./')
  await page.getByLabel('Open navigation').click()
  await page.getByLabel('Mobile navigation').getByText('Changelog').click()
  await expect(page.getByRole('status')).toContainText('Couldn’t refresh')
  await expect(page.getByText('GitHub Releases', { exact: true })).toHaveAttribute(
    'href',
    repository + '/releases',
  )
  const entry = { tag_name: 'v1.0.0', draft: false, published_at: '2026-01-01T00:00:00Z', body: '' }
  await page.route(api + '/releases?per_page=100&page=1', (route) =>
    route.fulfill({
      json: [
        entry,
        { ...entry, tag_name: 'draft', draft: true },
        { ...entry, tag_name: 'no-date', published_at: null },
        {
          ...entry,
          tag_name: 'v2.0.0-beta',
          prerelease: true,
          published_at: '2026-02-01T00:00:00Z',
          body: 'Live changes\n\n### Verify\n\n[Notes](docs/test.md)',
        },
      ],
    }),
  )
  await page.getByRole('button', { name: 'Retry' }).click()
  const entries = page.locator('article section')
  await expect(entries.first()).toContainText('Live changes')
  await expect(entries).toHaveCount(2)
  await expect(entries.first()).toContainText('Pre-release')
  await expect(entries.last()).toContainText('View release on GitHub')
  await page.getByText('Full release notes').click()
  await expect(entries.first().getByText('Notes', { exact: true })).toHaveAttribute(
    'href',
    repository + '/blob/v2.0.0-beta/docs/test.md',
  )
  await expect(page.getByRole('button', { name: 'Retry' })).toHaveCount(0)
})

test('static pages include repository content at phone width without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const page = await browser.newPage({
    baseURL,
    javaScriptEnabled: false,
    viewport: { width: 320, height: 740 },
  })
  await page.goto('roadmap/')
  await expect(page.locator('[data-roadmap-flow] svg').first()).toBeVisible()
  await expect(page.locator('[data-roadmap-flow] svg').first()).toHaveAccessibleName(/.+/)
  const headings = readFileSync('../ROADMAP.md', 'utf8').match(/^## .+$/gm) ?? []
  await expect(page.locator('article section')).toHaveCount(headings.length)
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
  await page.goto('changelog/')
  const history = JSON.parse(readFileSync('src/lib/generated/releases.json', 'utf8'))
  await expect(page.locator('article section')).toHaveCount(history.length)
  if (history.length) await expect(page.locator('article h2').first()).toContainText(history[0].tag)
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320)
  await page.close()
})

test('a new GitHub flowchart uses the active theme and respects reduced motion', async ({
  page,
}) => {
  await page.emulateMedia({ colorScheme: 'light', reducedMotion: 'reduce' })
  await page.route(api + '/contents/ROADMAP.md?ref=main', (route) =>
    route.fulfill({
      contentType: 'text/plain',
      body: [
        '# Roadmap',
        '',
        '```mermaid',
        'flowchart TD',
        '  accTitle: Updated plan',
        '  A("First goal") --> B("Next goal")',
        '```',
      ].join('\n'),
    }),
  )
  await page.goto('roadmap/')
  const graph = page.getByRole('img', { name: 'Updated plan' })
  await expect(graph).toBeVisible()
  await expect(graph).toContainText('Next goal')
  const edge = graph.locator('.edge path').first()
  await expect(edge).toHaveCSS('animation-name', 'none')
  const paint = () => edge.evaluate((el) => getComputedStyle(el).stroke)
  const light = await paint()
  await page.getByRole('button', { name: 'Toggle theme' }).click()
  await expect.poll(paint).not.toBe(light)
  await expect(graph).toHaveCount(1)
})

test('roadmap branches open checklists, replay and expand with the keyboard', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto('roadmap/')
  const flow = page.locator('[data-roadmap-flow]')
  await page.getByRole('button', { name: 'Explore EBS' }).click()
  await expect(page.getByRole('tab', { name: 'EBS' })).toHaveAttribute('aria-selected', 'true')
  await expect(flow).toContainText('Restore A')
  await expect(flow).toContainText('Probe VM B')
  await page.getByRole('button', { name: 'Replay', exact: true }).click()
  await expect
    .poll(() => flow.evaluate((el) => el.getAnimations({ subtree: true }).length))
    .toBeGreaterThan(0)
  await page.getByRole('button', { name: 'Expand diagram' }).click()
  await expect(page.getByRole('dialog').locator('svg.mermaid')).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(page.getByRole('dialog')).toHaveCount(0)
  for (const name of ['Installs', 'EBS', 'CI']) {
    await page.getByRole('tab', { name, exact: true }).click()
    await expect(flow.locator('svg')).toHaveAccessibleName(name)
    await page.getByRole('link', { name: /View \d+ checks/ }).click()
    await expect(page.locator('h3:target')).toBeVisible()
  }
})

test('the map pans inside the phone screen and the EBS illustration restores A', async ({
  page,
}) => {
  await page.setViewportSize({ width: 360, height: 800 })
  await page.goto('roadmap/')
  await page.getByRole('button', { name: 'Explore EBS' }).click()
  await expect(page.locator('[data-scene="disks"] .replace text')).toHaveText('SpookA')
  await expect(page.locator('[data-roadmap-flow]')).toContainText('Probe VM B')
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(360)
  await page.getByRole('button', { name: 'Expand', exact: true }).click()
  await expect(page.getByRole('dialog').locator('.node')).not.toHaveCount(0)
  await page.getByRole('button', { name: 'Close diagram' }).click()
  await expect(page.locator('[data-roadmap-flow]')).toContainText('Probe VM B')
})

test('timeline filters release highlights, preserves links and expands notes in compact view', async ({
  page,
}) => {
  const published = { draft: false, prerelease: false, published_at: '2026-12-13T00:00:00Z' }
  await page.route(api + '/releases?per_page=100&page=1', (route) =>
    route.fulfill({
      json: [
        {
          ...published,
          tag_name: 'v1.1.0',
          body: 'Use EBS. Follow the [guide](docs/setup.md).\n\n### Install\n\nOnly in the details.',
        },
        { ...published, tag_name: 'v1.0.1', body: '- Verify SSH. Log in with a key.' },
      ],
    }),
  )
  await page.goto('changelog/')
  const rows = page.locator('article section')
  await expect(rows).toHaveCount(2)
  await expect(rows.first().locator('.summary a')).toHaveAttribute(
    'href',
    repository + '/blob/v1.1.0/docs/setup.md',
  )
  await rows.first().getByRole('button', { name: 'EBS' }).click()
  await expect(rows).toHaveCount(1)
  await page.getByRole('button', { name: /Filter by topic/ }).click()
  await page.getByRole('menuitemradio', { name: 'SSH' }).click()
  await expect(page.getByRole('menu')).toHaveCount(0)
  await expect(rows).toContainText('Verify SSH')
  const input = page.getByRole('searchbox')
  await input.fill('only in the details')
  await expect(rows).toHaveCount(0)
  await page.getByRole('button', { name: 'Clear filters' }).click()
  await expect(rows).toHaveCount(2)
  await input.fill('only in the details')
  await expect(rows).toHaveCount(1)
  await page.getByRole('button', { name: 'Compact view' }).click()
  await expect(rows.locator('.track')).toBeHidden()
  await rows.locator('summary').click()
  await expect(rows.getByText('Only in the details.')).toBeVisible()
})

test('release test plan renders the reviewed GFM, tracks local progress and resets', async ({
  page,
}) => {
  const body = readFileSync('../fastlane/notes.md', 'utf8')
  const count =
    body.split('### Testing focus areas')[1].trim().split('\n\n')[0].split('\n').length - 2
  const release = { tag_name: 'v9.1.0', draft: false, published_at: '2026-01-01T00:00:00Z', body }
  await page.route(api + '/releases?per_page=100&page=1', (route) =>
    route.fulfill({ json: [release, { ...release, tag_name: 'v9.0.0', body: 'Older release' }] }),
  )
  await page.setViewportSize({ width: 360, height: 760 })
  await page.goto('changelog/')
  const entry = page.locator('[id="v9.1.0"]')
  const guide = entry.locator('details').filter({ hasText: 'Test this release' })
  await guide.locator('summary').click()
  const checks = guide.getByRole('button', { name: /^Tried / })
  await expect(checks).toHaveCount(count)
  await checks.first().focus()
  await page.keyboard.press('Space')
  await expect(checks.first()).toHaveAttribute('aria-pressed', 'true')
  await expect(guide.getByRole('status')).toContainText('1 of ' + count)
  await guide.getByRole('button', { name: /Reset checks/ }).click()
  await expect(checks.first()).toHaveAttribute('aria-pressed', 'false')
  await expect(guide.locator('a[href$="security/advisories/new"]')).toBeVisible()
  await expect(page.locator('[id="v9.0.0"]')).not.toContainText('Test this release')
  await expect(guide.locator('li.done')).toHaveCount(0)
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(360)
  await entry.getByText('Full release notes', { exact: true }).click()
  const rows = entry.locator('table tbody tr')
  await expect(rows).toHaveCount(count)
  await expect(guide.getByText('Expected', { exact: true })).toHaveCount(0)
  for (const [i, row] of (await rows.all()).entries()) {
    const [, action, result] = await row.locator('td').allTextContents()
    await expect(guide.locator('ol > li').nth(i).locator('.markdown')).toHaveText(
      action + ' ' + result,
    )
  }
})
