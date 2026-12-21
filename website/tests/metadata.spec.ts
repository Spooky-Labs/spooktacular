import { expect, test } from '@playwright/test'
import { readFileSync, globSync } from 'node:fs'
import { strict as assert } from 'node:assert'
import { origin } from '../src/lib/link-previews.mjs'

test('static metadata, previews and sitemap agree without JavaScript', () => {
  const xml = readFileSync('build/sitemap.xml', 'utf8')
  const locations = Array.from(xml.matchAll(/<loc>([^<]+)<\/loc>/g), (m) => m[1])
  const titles = new Set<string>()
  const urls = new Set<string>()
  const previews = new Set<string>()
  for (const file of globSync('build/**/index.html')) {
    const head = readFileSync(file, 'utf8').split('</head>')[0]
    if (head.includes('http-equiv="refresh"')) {
      const target = head.match(/content="0;url=([^"]+)"/)?.[1]
      const prefix = process.env.BASE_PATH ?? ''
      assert(file.startsWith('build/docs/documentation/spookcore/'), file)
      assert(target?.startsWith(prefix + '/docs/documentation/'), file)
      const path = target!.slice(prefix.length + 1)
      assert(head.includes('rel="canonical" href="' + origin + path + '"'), file)
      assert(locations.includes(origin + path), file)
      continue
    }
    function field(pattern: RegExp) {
      const matches = Array.from(head.matchAll(pattern))
      assert.equal(matches.length, 1, file + ' ' + pattern)
      assert(matches[0][1].trim(), file + ' ' + pattern)
      return matches[0][1]
    }
    const meta = (key: string) =>
      field(new RegExp('(?:property|name)="' + key + '" content="([^"]+)"', 'g'))
    const canonical = field(/rel="canonical" href="([^"]+)"/g)
    const page = field(/<title>(.+?)<\/title>/g)
    assert.equal(meta('og:url'), canonical, file)
    assert.equal(meta('twitter:title'), meta('og:title'), file)
    assert.equal(meta('twitter:description'), meta('description'), file)
    assert.equal(meta('og:description'), meta('description'), file)
    const image = meta('og:image')
    assert.equal(meta('twitter:image'), image, file)
    assert.equal(meta('twitter:image:alt'), meta('og:image:alt'), file)
    assert.equal(meta('twitter:card'), 'summary_large_image', file)
    assert.equal(new URL(image).origin + '/', origin)
    if (!previews.has(image)) {
      const png = readFileSync('build' + new URL(image).pathname)
      assert.equal(png.readUInt32BE(16), 1200)
      assert.equal(png.readUInt32BE(20), 630)
      previews.add(image)
    }
    const graph = JSON.parse(field(/<script type="application\/ld\+json">(.+?)<\/script>/g))[
      '@graph'
    ]
    assert.equal(graph[0].url, canonical, file)
    if (file.endsWith('/from-the-host-to-the-guest/index.html')) {
      assert.equal(canonical, origin + 'docs/tutorials/spooktacular/')
      continue
    }
    assert.equal(canonical, origin + file.slice('build/'.length, -'index.html'.length), file)
    assert(!titles.has(page), 'Duplicate title ' + page)
    titles.add(page)
    urls.add(canonical)
  }
  expect(previews.size).toBeGreaterThan(10)
  expect(locations.sort()).toEqual([...urls].sort())
  expect(readFileSync('build/robots.txt', 'utf8')).toContain('Sitemap: ' + origin + 'sitemap.xml')
})

test('the browser keeps a single canonical and preview after hydration', async ({ page }) => {
  await page.route('https://api.github.com/**', (r) => r.abort())
  for (const path of ['./', 'docs/', 'docs/documentation/spooktacular/independentstorage/']) {
    await page.goto(path)
    await page.waitForLoadState('networkidle')
    await expect(page.locator('link[rel=canonical]')).toHaveCount(1)
    await expect(page.locator('meta[property="og:title"]')).toHaveAttribute(
      'content',
      await page.title(),
    )
    await expect(page.locator('script[type="application/ld+json"]')).toHaveCount(1)
  }
})
