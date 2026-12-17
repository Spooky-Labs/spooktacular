<script lang="ts">
  import { ArrowUpRight, Download } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository, type Release } from './links'
  let { release }: { release: Release } = $props()
</script>

{#if release}
  <Button href={release.url} size="lg" class="h-11 gap-2.5 px-5! text-[15px]">
    <Download data-icon="inline-start" />Download {release.version}
  </Button>
{:else}
  <Button href={repository + '/releases/latest'} size="lg" class="h-11">
    Download on GitHub <ArrowUpRight data-icon="inline-end" />
  </Button>
{/if}
