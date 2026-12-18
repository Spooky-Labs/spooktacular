import { existsSync, readFileSync, globSync } from 'node:fs'
import { test, expect } from '@playwright/test'
import { api } from '../src/lib/release.mjs'

test('guides, CLI, API and tutorial work with scripting disabled', async ({ browser, baseURL }) => {
  const p = await browser.newPage({
    baseURL,
    javaScriptEnabled: false,
    viewport: { width: 320, height: 720 },
  })
  for (const [url, term] of [
    ['docs/', 'spook doctor'],
    ['docs/documentation/spooktacular/installation/', 'Mac login password'],
    ['docs/documentation/spooktacular/aws/', 'spook --dry-run storage move dev'],
    ['docs/documentation/spooktacular/benchmarking/', 'openssl speed -elapsed -multi 4 sha256'],
    ['docs/documentation/spooktacular/servertesting/', 'sh test/integration.sh --inventory'],
    ['docs/documentation/spooktacular/independentstorage/', 'spook storage attach'],
    ['docs/documentation/spooktacular/commands/', 'spook storage move'],
    ['docs/documentation/spookcore/cli/', 'Parse and dispatch'],
    ['docs/tutorials/spooktacular/firstsession/', 'spook --version'],
  ]) {
    await p.goto(url)
    await expect(p.locator('main article')).toContainText(term)
    if (url.endsWith('/aws/')) {
      await expect(p.locator('main article')).toContainText('sudo -n -k /usr/bin/true')
      await expect(p.locator('main article')).toContainText('brew install --cask spooky-labs/tap/spooktacular')
      await expect(p.locator('main article')).toContainText('ec2-user has passwordless sudo')
    }
    expect(await p.evaluate(() => document.documentElement.scrollWidth), url).toBe(320)
  }
  await expect(p.locator('article .workflow')).toHaveCount(1)
  await expect(p.locator('article .sequence')).toHaveCount(1)
  const question = p
    .locator('article details')
    .filter({ hasText: 'The guest sent an SSH identification line.' })
  await question.locator('summary').click()
  await expect(question.getByText('Correct', { exact: true })).toBeVisible()
  await p.close()
})

test('AWS storage search leads to TCC guidance and a read-only service check', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  await page.goto('docs/')
  await page.getByRole('searchbox').fill('TCC')
  await page.locator('#matches a').filter({ hasText: 'Full Disk Access' }).click()
  await expect(page).toHaveURL(/\/spooktacular\/aws\/#diagnose-tcc/i)
  await expect(page.locator('h2:target')).toContainText('TCC')
  const article = page.locator('main article')
  await expect(article).toContainText('spook --dry-run config set storage.path')
  await expect(article).toContainText('spook --dry-run storage move dev')
  await expect(article).toContainText('Keep SIP enabled')
  await expect(article.getByRole('link', { name: 'One disk per guest' }).first()).toHaveAttribute(
    'href',
    /\/spooktacular\/independentstorage\/$/,
  )
})

test('AWS readers can follow the host and guest benchmark without changing cloud settings', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  await page.goto('docs/documentation/spooktacular/aws/')
  await page.locator('article .prose-doc').getByRole('link', { name: 'Benchmark on AWS' }).first().click()
  await expect(page).toHaveURL(/\/spooktacular\/benchmarking\/$/)
  const article = page.locator('main article')
  await expect(article.locator('[data-scene="benchmark"] .volume')).toHaveText('EBS')
  await expect(article).toContainText('bench_disk /Volumes/Build/bench')
  await expect(article).toContainText('bench_disk "$HOME"')
  await expect(article).toContainText('Restore the original throughput')
  await expect(article.locator('pre').filter({ hasText: 'aws ec2' })).toHaveCount(1)
  await expect(article.locator('pre').filter({ hasText: 'aws ec2' })).toContainText('describe-volumes')
})

test('search goes directly to a command and loads no DocC runtime', async ({ page }) => {
  const requests: string[] = []
  page.on('request', (r) => requests.push(r.url()))
  await page.route(api + '**', (r) => r.abort())
  await page.goto('docs/')
  const field = page.getByRole('searchbox')
  await field.fill('spook storage move')
  const hit = page.locator('#matches a').first()
  await expect(hit).toContainText('spook storage move')
  await hit.click()
  await expect(page).toHaveURL(/commands\/#spook-storage-move/i)
  await expect(page.locator('h2:target')).toHaveText('spook storage move')
  expect(requests.filter((s) => /\/docs\/(data|js|css)\//.test(s))).toEqual([])
})

test('static articles preserve DocC prose, declarations and runnable examples', async ({ page }) => {
  const source = '../build/WebsiteDocumentation/site/data/'
  const files = globSync('**/*.json', { cwd: source })
  expect(files.length).toBeGreaterThan(700)
  const errors: string[] = []
  for (const file of files) {
    const node = JSON.parse(readFileSync(source + file, 'utf8'))
    const path = 'build/docs/' + file.slice(0, -5) + '/index.html'
    const prose = await page.evaluate((html) => {
      const doc = new DOMParser().parseFromString(html, 'text/html')
      return doc.querySelector('main article')?.textContent ?? ''
    }, readFileSync(path, 'utf8'))
    if (!prose) throw Error('Missing article in ' + path)
    function check(value: string) {
      if (!prose.includes(value)) errors.push(file + ' missing ' + value.slice(0, 100))
    }
    // Walk only authored content. The references dictionary also includes other pages.
    function visit(value: unknown) {
      if (Array.isArray(value)) return value.forEach(visit)
      if (!value || typeof value !== 'object') return
      const item = value as Record<string, unknown>
      if (item.type === 'text') check(String(item.text))
      if (item.type === 'codeVoice') check(String(item.code))
      if (item.type === 'heading' && item.text !== 'Overview') check(String(item.text))
      if (item.type === 'step' && typeof item.code === 'string')
        check(node.references[item.code].content.join('\n'))
      if (item.type === 'codeListing' && Array.isArray(item.code)) check(item.code.join('\n'))
      if (Array.isArray(item.tokens)) check(item.tokens.map((t) => t.text).join(''))
      if (Array.isArray(item.parameters)) for (const p of item.parameters) check(p.name)
      Object.values(item).forEach(visit)
    }
    visit([node.abstract, node.primaryContentSections, node.sections])
    if (file === 'documentation/spooktacular/commands.json') {
      const reference = readFileSync('../docs/commands.md', 'utf8')
      for (const [, help] of reference.matchAll(/^```text\n([\s\S]*?)\n```/gm)) check(help)
    }
  }
  expect(errors).toEqual([])
})

test('static handbook pages have working internal links and section targets', () => {
  const pages = new Map<string, string>()
  for (const file of globSync('build/docs/**/index.html'))
    pages.set(file, readFileSync(file, 'utf8'))
  const errors = new Set<string>()
  const prefix = process.env.BASE_PATH ?? ''
  for (const [file, source] of pages) {
    for (const [, href] of source.matchAll(/(?:href|src)="([^"]*)"/g)) {
      if (!href.startsWith('/') && !href.startsWith('#')) continue
      const [path, anchor] = href.split('#')
      const target = path
        ? 'build' + path.slice(prefix.length) + (path.endsWith('/') ? 'index.html' : '')
        : file
      if (!pages.has(target) && !existsSync(target)) errors.add(href)
      else if (
        anchor &&
        !(pages.get(target) ?? readFileSync(target, 'utf8')).includes('id="' + anchor + '"')
      )
        errors.add(href + ' in ' + target)
    }
  }
  expect(pages.size).toBeGreaterThan(700)
  expect([...errors]).toEqual([])
})

test('the hero assembles in order, replays and respects reduced motion', async ({ page }) => {
  await page.route(api + '**', (r) => r.abort())
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto('./')
  const replay = page.getByRole('button', { name: 'Replay VM animation' })
  const slider = page.getByRole('slider', { name: 'VM animation' })
  await expect(replay).toBeVisible({ timeout: 10000 })
  await replay.click()
  await expect(page.getByRole('button', { name: 'Pause VM animation' })).toBeVisible()
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await expect(replay).toBeHidden()
  await expect(slider).toHaveAttribute('aria-valuenow', '200')
  const diagram = page.locator('#layout')
  const track = (await diagram.locator('[data-slot=slider-track]').boundingBox())!
  const seek = async (step: number) =>
    page.mouse.click(track.x + (track.width * step) / 200, track.y + 1)
  await seek(10)
  const reveal = Number(await diagram.locator('#scan-0 rect').getAttribute('height'))
  expect(reveal).toBeGreaterThan(0)
  expect(reveal).toBeLessThan(212)
  await expect(diagram.locator('.circuit').first()).toHaveAttribute('opacity', '0')
  await seek(80)
  await expect(diagram.locator('.circuit').first()).toHaveAttribute('opacity', '1')
  await expect(diagram.locator('.captions > g').first()).toHaveAttribute('opacity', '0')
  await diagram.getByRole('button', { name: '1 VM', exact: true }).click()
  await expect(diagram.locator('.captions > g').first()).toHaveAttribute('opacity', '1')
  await expect(diagram.locator('.captions > g').last()).toHaveAttribute('opacity', '0')
  await slider.press('End')
  await expect(diagram.locator('.captions > g').last()).toHaveAttribute('opacity', '1')
  await expect(diagram.locator('.vm').first()).toHaveCSS('animation-name', 'none')
})

test('only the second disk is replaced and the reader can replay the operation', async ({
  page,
}) => {
  await page.route(api + '**', (route) => route.abort())
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.goto('docs/documentation/spooktacular/independentstorage/')
  const disks = page.locator('.study .volume')
  await expect(disks.first()).toHaveText('SpookA')
  await expect(disks.first()).toHaveCSS('animation-name', 'none')
  await expect(disks.last()).toHaveText('SpookB')
  await expect(disks.last()).toHaveCSS('animation-name', 'swap')
  await disks.last().evaluate((el) => el.getAnimations().forEach((a) => a.finish()))
  await page.getByRole('button', { name: 'Replay animation for Independent disks' }).click()
  await expect
    .poll(() => disks.last().evaluate((el) => el.getAnimations()[0]?.playState))
    .toBe('running')
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await expect(disks.last()).toHaveCSS('animation-name', 'none')
  const art = readFileSync('../docs/assets/guest-storage.svg', 'utf8')
  expect(
    await page.evaluate(
      (svg) => new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement.localName,
      art,
    ),
  ).toBe('svg')
})

test('each architecture sequence uses the same M4 enclosure as the interactive hero', async ({
  page,
}) => {
  await page.route(api + '**', (r) => r.abort())
  await page.goto('./')
  const geometry = () =>
    page
      .locator('.mini-art')
      .first()
      .locator('defs path[id*="mini-"]')
      .evaluateAll((paths) => paths.map((p) => p.getAttribute('d')))
  const hero = await geometry()
  expect(hero).toHaveLength(4)
  for (const [guide, name, action] of [
    ['guestaccess', 'Access', 'SSH greeting'],
    ['lifecycle', 'Shutdown', 'guestDidStop'],
  ]) {
    await page.goto('docs/documentation/spooktacular/' + guide + '/')
    const scene = page.locator('[data-scene="' + name + '"]')
    await expect(scene).toContainText(action)
    await expect(scene.locator('.flow')).toHaveCount(3)
    await expect(scene.locator('.wire .ports')).toHaveCount(1)
    await expect(scene.locator('.wire [mask]')).toHaveCount(1)
    expect(await geometry()).toEqual(hero)
  }
  for (const [guide, name] of [
    ['architecture', 'Control'],
    ['environments', 'recipe'],
  ]) {
    await page.goto('docs/documentation/spooktacular/' + guide + '/')
    const scene = page.locator('[data-scene="' + name + '"]')
    expect(await geometry()).toEqual(hero)
    await expect(scene.locator('.wire .ports')).toHaveCount(1)
    await expect(scene.locator('.wire [mask]')).toHaveCount(1)
    await expect(scene.locator('li')).toHaveCount(3)
    await expect(scene.locator('.online')).toHaveText(
      name === 'Control' ? 'dev · running' : 'Runner installed',
    )
    await expect(scene).toContainText(name === 'Control' ? 'spook run dev' : 'runner.json')
    await scene.scrollIntoViewIfNeeded()
    await expect(scene).not.toHaveClass(/waiting/)
    await expect(scene.locator('.level').last()).toHaveCSS(
      'animation-name',
      name === 'Control' ? 'fill-guest' : 'install-runner',
    )
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await expect(scene.locator('.level').last()).toHaveCSS('animation-name', 'none')
    await expect(scene.locator('.online')).toHaveCSS('opacity', '1')
    await page.emulateMedia({ reducedMotion: 'no-preference' })
  }
})
