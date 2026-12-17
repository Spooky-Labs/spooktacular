<script lang="ts">
  import { onMount } from 'svelte'
  import { ModeWatcher } from 'mode-watcher'
  import Navigation from './Navigation.svelte'
  import metadata from './generated/repository.json'
  import { watchRepository } from './github'
  let stars = $state<number | null>(metadata.stars)
  let version = $state(metadata.snapshot.version)
  onMount(() =>
    watchRepository(
      (n) => (stars = n),
      (r) => {
        if (r) version = r.version
      },
    ),
  )
</script>

<ModeWatcher />
<a class="sr-only focus:not-sr-only" href="#main">Skip to content</a>
<Navigation page="docs" {stars} {version} />
