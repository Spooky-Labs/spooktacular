<script lang="ts">
  import { ArrowUpRight, Download } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository, type Release } from './links'
  let { release }: { release: Release } = $props()
</script>

{#if release}
  <Button
    href={release.url}
    size="lg"
    class="min-h-11 h-auto! whitespace-normal text-center gap-2 px-4! text-sm"
  >
    <Download data-icon="inline-start" /><span>
      Download {release.version}<span class="sr-only"> for macOS on Apple Silicon</span> (.pkg, {(
        release.size / 1000000
      ).toFixed(1)} MB)
    </span>
  </Button>
{:else}
  <Button href={repository + '/releases/latest'} size="lg" class="h-11">
    Download on GitHub <ArrowUpRight data-icon="inline-end" />
  </Button>
{/if}
