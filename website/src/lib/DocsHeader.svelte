<script lang="ts">
  import { onMount } from 'svelte'
  import { ModeWatcher } from 'mode-watcher'
  import Navigation from './Navigation.svelte'
  import type { Release } from './links'
  import metadata from './generated/repository.json'
  import { watchRepository } from './github'
  let stars = $state<number | null>(metadata.stars)
  let release = $state<Release>(metadata.snapshot)
  onMount(() =>
    watchRepository(
      (n) => (stars = n),
      (latest) => (release = latest),
    ),
  )
</script>

<ModeWatcher />
<a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
<Navigation page="docs" {stars} version={release?.version} />
