import { hydrate, mount } from 'svelte'
import './app.css'
import App from './App.svelte'
import { pages, type SitePage } from './lib/pages'

const target = document.getElementById('app')!
const path = location.pathname
  .slice(import.meta.env.BASE_URL.length)
  .replace(/(\/index.html|\/)$/, '')
const page: SitePage =
  (Object.keys(pages) as SitePage[]).find((key) => pages[key].path === path + '/') ?? 'home'
// Keep the CLI link in the project README usable.
if (page === 'home' && ['#demo', '#network'].includes(location.hash)) {
  location.replace(import.meta.env.BASE_URL + pages.features.path + location.hash)
} else {
  const options = { target, props: { page } }
  if (target.childElementCount) hydrate(App, options)
  else mount(App, options)
}
