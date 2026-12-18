import { hydrate, mount } from 'svelte'
import './app.css'
import './lib/machines.css'
import './handbook.css'
import { pages, type SitePage } from './lib/pages'

const target = document.getElementById('app')!
const path = location.pathname
  .slice(import.meta.env.BASE_URL.length)
  .replace(/(\/index.html|\/)$/, '')
const page: SitePage =
  (Object.keys(pages) as SitePage[]).find((key) => pages[key].path === path + '/') ?? 'home'
// Keep the CLI link in the project README usable.
const header = document.getElementById('docs-header')
if (header) {
  const { enhance } = await import('./lib/handbook')
  enhance(header)
} else if (page === 'home' && ['#demo', '#network'].includes(location.hash)) {
  location.replace(import.meta.env.BASE_URL + pages.features.path + location.hash)
} else {
  const { default: App } = await import('./App.svelte')
  const Project =
    page === 'roadmap' || page === 'changelog'
      ? (await import('./lib/Project.svelte')).default
      : undefined
  const options = { target, props: { page, Project } }
  if (target.childElementCount) hydrate(App, options)
  else mount(App, options)
}

// The complete diagram is the default for static readers. Play a scene once,
// when the reader reaches the associated workflow.
if ('IntersectionObserver' in window && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
  const observer = new IntersectionObserver(
    (entries) => {
      for (const { target, intersectionRatio } of entries) {
        if (intersectionRatio < 0.35) continue
        target.classList.remove('waiting')
        observer.unobserve(target)
      }
    },
    { threshold: 0.35 },
  )
  document.querySelectorAll('.scene, [data-roadmap-flow]').forEach((scene) => {
    scene.classList.add('playing', 'waiting')
    observer.observe(scene)
    scene
      .closest('.study')
      ?.querySelector('button')
      ?.addEventListener('click', () => {
        scene.classList.remove('waiting', 'playing')
        // Flush the idle state so CSS starts a fresh timeline on replay.
        scene.getBoundingClientRect()
        scene.classList.add('playing')
      })
  })
}
