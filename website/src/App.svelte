<script lang="ts">
  import { onMount } from 'svelte'
  import { ModeWatcher } from 'mode-watcher'
  import Navigation from '$lib/Navigation.svelte'
  import Footer from '$lib/Footer.svelte'
  import License from '$lib/License.svelte'
  import Home from '$lib/Home.svelte'
  import Features from '$lib/Features.svelte'
  import Downloads from '$lib/Downloads.svelte'
  import { Simulation } from '$lib/simulation.svelte'
  import { pages, type SitePage } from '$lib/pages'
  import { type Release } from '$lib/links'
  import { watchRepository } from '$lib/github'
  import metadata from '$lib/generated/repository.json'

  let { page }: { page: SitePage } = $props()
  const details = $derived(pages[page])
  const canonical = $derived('https://spooktacular.io/' + details.path)
  const lab = new Simulation()
  let release = $state<Release>(metadata.snapshot)

  let stars = $state<number | null>(metadata.stars)
  onMount(() =>
    watchRepository(
      (count) => {
        stars = count
      },
      (latest) => {
        release = latest
      },
    ),
  )

  // Carry just the state of the two diagram guests between pages in this tab.
  // Never store typed input, command history or other guest names.
  const key = 'spooktacular:demo-guests'
  function restore() {
    try {
      const saved = JSON.parse(sessionStorage.getItem(key) ?? 'null')
      if (!saved) return
      for (const g of lab.guests.slice(0, 2)) {
        const state = saved[g.name]
        if (['running', 'paused', 'stopped'].includes(state)) g.state = state
      }
      if (saved.active === 'dev' || saved.active === 'build') lab.lastGuest = saved.active
      lab.lines = []
      lab.run(lab.guests.some((g) => g.state === 'stopped') ? 'spook ps -a' : 'spook ps')
    } catch {
      /* Storage is optional. */
    }
  }
  onMount(() => {
    if (page !== 'features' && page !== 'home') return
    restore()
    function save() {
      try {
        sessionStorage.setItem(
          key,
          JSON.stringify({
            dev: lab.guests[0].state,
            build: lab.guests[1].state,
            active: lab.lastGuest,
          }),
        )
      } catch {
        /* Storage is optional. */
      }
    }
    function onShow(e: PageTransitionEvent) {
      if (e.persisted) restore()
    }
    window.addEventListener('pagehide', save)
    window.addEventListener('pageshow', onShow)
    return () => {
      window.removeEventListener('pagehide', save)
      window.removeEventListener('pageshow', onShow)
    }
  })
</script>

<svelte:head>
  <title>{details.title}</title>
  <meta name="description" content={details.description} />
  <meta property="og:title" content={details.title} />
  <meta property="og:description" content={details.description} />
  <meta property="og:url" content={canonical} />
  <link rel="canonical" href={canonical} />
</svelte:head>
<ModeWatcher />
<a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
<Navigation {page} {stars} version={release?.version} />
<main id="main">
  {#if page === 'features'}
    <Features {lab} />
  {:else if page === 'downloads'}
    <Downloads {release} />
  {:else if page === 'license'}
    <License />
  {:else}
    <Home {lab} {release} />
  {/if}
</main>
<Footer />
