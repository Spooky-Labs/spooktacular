import { api } from './release.mjs'

// Browser and build-time requests are public. Never put a GitHub token into the site.
async function request(path, accept, signal) {
  const response = await fetch(api + path, {
    headers: { Accept: accept },
    cache: 'no-cache',
    credentials: 'omit',
    signal,
  })
  if (!response.ok) throw Error('GitHub returned ' + response.status)
  return response
}

export async function roadmap(signal) {
  const response = await request(
    '/contents/ROADMAP.md?ref=main',
    'application/vnd.github.raw+json',
    signal,
  )
  const text = await response.text()
  if (!text.trim()) throw Error('Empty roadmap')
  return text
}

export function published(rows) {
  if (!Array.isArray(rows)) throw Error('Invalid GitHub release list')
  return rows
    .filter(
      (r) =>
        r?.draft === false &&
        typeof r.tag_name === 'string' &&
        r.tag_name &&
        typeof r.published_at === 'string' &&
        Number.isFinite(Date.parse(r.published_at)),
    )
    .map((r) => ({
      tag: r.tag_name,
      date: r.published_at,
      name: typeof r.name === 'string' ? r.name : '',
      body: typeof r.body === 'string' ? r.body : '',
      prerelease: r.prerelease === true,
    }))
    .sort((a, b) => Date.parse(b.date) - Date.parse(a.date))
}

export async function releases(signal) {
  const result = []
  for (let page = 1; ; page++) {
    const response = await request(
      '/releases?per_page=100&page=' + page,
      'application/vnd.github+json',
      signal,
    )
    const rows = await response.json()
    if (!Array.isArray(rows)) throw Error('Invalid GitHub response')
    result.push(...rows)
    if (rows.length < 100) break
  }
  return published(result)
}
