import { existsSync, readFileSync, globSync } from 'node:fs'
import { test, expect } from '@playwright/test'
import { api } from '../src/lib/release.mjs'

test('guides, CLI, implementation and tutorial work with scripting disabled', async ({
  browser,
  baseURL,
}) => {
  const p = await browser.newPage({
    baseURL,
    javaScriptEnabled: false,
    viewport: { width: 320, height: 720 },
  })
  for (const [url, term] of [
    ['docs/', 'spook doctor'],
    ['docs/documentation/spooktacular/linux/', 'spook create ci-linux --os linux'],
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
      await expect(p.locator('main article')).toContainText(
        'brew install --cask spooky-labs/tap/spooktacular',
      )
      await expect(p.locator('main article')).toContainText('ec2-user has passwordless sudo')
    }
    expect(await p.evaluate(() => document.documentElement.scrollWidth), url).toBe(320)
  }
  await expect(p.locator('article .workflow')).toHaveCount(1)
  await expect(p.locator('article .sequence')).toHaveCount(1)
  const question = p
    .locator('article details')
    .filter({ hasText: 'The host reserved this address for the VM.' })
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

test('AWS readers can follow the host and guest benchmark without changing cloud settings', async ({
  page,
}) => {
  await page.route(api + '**', (route) => route.abort())
  await page.goto('docs/documentation/spooktacular/aws/')
  await page
    .locator('article .prose-doc')
    .getByRole('link', { name: 'Benchmark on AWS' })
    .first()
    .click()
  await expect(page).toHaveURL(/\/spooktacular\/benchmarking\/$/)
  const article = page.locator('main article')
  await expect(article.locator('[data-scene="benchmark"] .volume')).toHaveText('EBS')
  await expect(article).toContainText('bench_disk /Volumes/Build/bench')
  await expect(article).toContainText('bench_disk "$HOME"')
  await expect(article).toContainText('Restore the original throughput')
  await expect(article.locator('pre').filter({ hasText: 'aws ec2' })).toHaveCount(1)
  await expect(article.locator('pre').filter({ hasText: 'aws ec2' })).toContainText(
    'describe-volumes',
  )
})

test('search goes directly to a command without loading page data', async ({ page }) => {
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

test('every Markdown chapter and CLI help example reaches the static handbook', async ({
  page,
}) => {
  const articles = new Map<string, string>()
  for (const file of globSync('build/docs/**/index.html')) {
    const html = readFileSync(file, 'utf8')
    const source = html.match(/class="source"\s+href="[^"]+\/blob\/main\/([^"]+)"/)?.[1]
    if (source) articles.set(source, html)
  }
  const guides = globSync('Documentation/{Guides,Reference,Architecture,Testing}/*.md', {
    cwd: '..',
  }).filter(
    (s) =>
      ![
        'Documentation/Reference/Homebrew.md',
        'Documentation/Reference/GeneratedCommands.md',
      ].includes(s),
  )
  expect([...articles.keys()].sort()).toEqual(guides.sort())
  for (const [source, html] of articles) {
    const rendered = await page.evaluate((html) => {
      const article = new DOMParser()
        .parseFromString(html, 'text/html')
        .querySelector('main article')!
      return {
        title: article.querySelector('h1')?.textContent,
        headings: Array.from(article.querySelectorAll('.prose-doc h2'), (h) => h.textContent),
        examples: Array.from(article.querySelectorAll('pre code'), (code) => code.textContent),
      }
    }, html)
    let markdown = readFileSync('../' + source, 'utf8')
    expect(rendered.title).toBe(
      markdown
        .split('\n')[0]
        .slice(2)
        .replace(/^\p{Extended_Pictographic}\uFE0F? /u, ''),
    )
    if (source === 'Documentation/Reference/Commands.md')
      markdown += readFileSync('../Documentation/Reference/GeneratedCommands.md', 'utf8')
    expect(rendered.headings, source).toEqual(
      Array.from(markdown.matchAll(/^## (.+)$/gm), (match) => match[1].replaceAll('`', '')),
    )
    for (const [, content] of markdown.matchAll(/^```\w*\n([\s\S]*?)\n```/gm))
      expect(rendered.examples, source).toContain(content)
  }
})

test('first boot and disk diagrams replay and remain readable without motion', async ({ page }) => {
  await page.route(api + '**', (route) => route.abort())
  for (const [chapter, name, selector] of [
    ['aws', 'Job', '.step-name'],
    ['storage', 'Layers', '.layer-write'],
  ]) {
    await page.emulateMedia({ reducedMotion: 'no-preference' })
    await page.goto('docs/documentation/spooktacular/' + chapter + '/')
    const scene = page.locator('[data-scene="' + name + '"]')
    await scene.scrollIntoViewIfNeeded()
    await expect(scene).toHaveAccessibleName(/.+/)
    await scene.locator('..').getByRole('button').click()
    await expect(scene.locator(selector).first()).not.toHaveCSS('animation-name', 'none')
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await expect(scene.locator(selector).first()).toHaveCSS('animation-name', 'none')
    await expect(scene.locator(selector).first()).toHaveCSS('opacity', '1')
  }
})

test('old symbol bookmarks lead to a maintained guide without JavaScript', async ({
  browser,
  baseURL,
}) => {
  const page = await browser.newPage({ javaScriptEnabled: false, baseURL })
  for (const [bookmark, heading] of [
    ['spook/cp', 'Move guest access into your own tools'],
    ['hardware', 'Virtualization on Apple Silicon'],
  ]) {
    await page.goto('docs/documentation/spookcore/' + bookmark + '/')
    await expect(page.locator('h1')).toHaveText(heading)
  }
  await page.close()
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
  const index = JSON.parse(readFileSync('build/docs/search.json', 'utf8'))
  for (const [, url] of index) {
    const [path, anchor] = url.split('#')
    const page = pages.get('build' + path.slice(prefix.length) + 'index.html')
    if (!page || (anchor && !page.includes('id="' + anchor + '"'))) errors.add(url)
  }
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
  const art = readFileSync('../Documentation/Assets/guest-storage.svg', 'utf8')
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
    ['guestaccess', 'Access', 'Your SSH client'],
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
    ['environments', 'runner'],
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
    await expect(scene).toContainText(name === 'Control' ? 'spook run dev' : 'github-runner.sh')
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
