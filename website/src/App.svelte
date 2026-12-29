<script lang="ts">
  import Meta from './lib/Meta.svelte'
  import { onMount } from 'svelte'
  import { ModeWatcher } from 'mode-watcher'
  import Navigation from '$lib/Navigation.svelte'
  import Footer from '$lib/Footer.svelte'
  import Press from './lib/Press.svelte'
  import License from '$lib/License.svelte'
  import Home from '$lib/Home.svelte'
  import Product from './lib/Product.svelte'
  import Features from '$lib/Features.svelte'
  import Downloads from '$lib/Downloads.svelte'
  import { pages, type SitePage } from '$lib/pages'
  import { type Release } from '$lib/links'
  import { watchRepository } from '$lib/github'
  import metadata from '$lib/generated/repository.json'

  let {
    page,
    Project,
  }: { page: SitePage; Project?: typeof import('./lib/Project.svelte').default } = $props()
  const details = $derived(pages[page])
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
</script>

<Meta {...details} />
<ModeWatcher />
<a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
<Navigation {page} {stars} version={release?.version} />
<main id="main">
  {#if Project && (page === 'roadmap' || page === 'changelog')}
    <Project {page} />
  {:else if page === 'server' || page === 'desktop'}
    <Product {page} />
  {:else if page === 'features'}
    <Features />
  {:else if page === 'downloads'}
    <Downloads {release} />
  {:else if page === 'press'}
    <Press />
  {:else if page === 'license'}
    <License />
  {:else}
    <Home {release} />
  {/if}
</main>
<Footer />
