import { render } from 'svelte/server'
import App from './App.svelte'
import type { SitePage } from './lib/pages'
export { pages } from './lib/pages'

export function prerender(page: SitePage) {
  return render(App, { props: { page } })
}
