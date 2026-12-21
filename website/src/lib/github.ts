import { api, installer } from './release.mjs'
import type { Release } from './links'

// Keep GitHub credentials out of the browser. Let its HTTP cache revalidate
// with GitHub's ETags. An idle tab never polls or starts overlapping requests.
export function watchRepository(
  setStars: (count: number) => void,
  setRelease: (release: Release) => void,
) {
  const controller = new AbortController()
  let pending = false
  let next = 0
  const retryKey = 'spooktacular:retry-at'
  const starKey = 'spooktacular:stars'
  function read(key: string) {
    try {
      return localStorage.getItem(key)
    } catch {
      return null
    }
  }
  function write(key: string, value: number) {
    try {
      localStorage.setItem(key, String(value))
    } catch {
      // Storage is optional.
    }
  }

  const saved = read(starKey)
  if (
    saved &&
    /^\d+$/.test(saved) &&
    Number.isSafeInteger(Number(saved)) &&
    Date.now() - Number(read(starKey + ':time')) < 3_600_000
  ) {
    setStars(Number(saved))
  }

  async function request(path: string) {
    if (controller.signal.aborted || Date.now() < Number(read(retryKey))) return
    try {
      const response = await fetch(api + path, {
        headers: { Accept: 'application/vnd.github+json' },
        signal: AbortSignal.any([controller.signal, AbortSignal.timeout(5000)]),
        cache: 'no-cache',
      })
      const exhausted = response.headers.get('x-ratelimit-remaining') === '0'
      if (exhausted || response.status === 403 || response.status === 429) {
        const reset = exhausted ? Number(response.headers.get('x-ratelimit-reset')) * 1000 : 0
        const delay = Number(response.headers.get('retry-after')) * 1000
        next = Math.max(Date.now() + (delay || 60_000), reset || 0)
        write(retryKey, next)
      }
      if (response.ok) return await response.json()
    } catch {
      // Stars can stay cached. A failed installer lookup falls back to GitHub’s latest page.
    }
  }

  async function refresh() {
    if (document.hidden || pending || Date.now() < next) return
    pending = true
    next = Date.now() + 60_000
    try {
      // Resolve the package independently of the star count.
      const latest = await request('/releases/latest')
      if (controller.signal.aborted) return
      setRelease(installer(latest))
      const count = (await request(''))?.stargazers_count
      if (Number.isSafeInteger(count) && count >= 0) {
        setStars(count)
        write(starKey, count)
        write(starKey + ':time', Date.now())
      }
    } finally {
      pending = false
    }
  }
  void refresh()
  document.addEventListener('visibilitychange', refresh)
  window.addEventListener('pageshow', refresh)
  return () => {
    controller.abort()
    document.removeEventListener('visibilitychange', refresh)
    window.removeEventListener('pageshow', refresh)
  }
}
