<script lang="ts">
  import { Download, ArrowUpRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { beta } from './companions'
  import { repository } from './links'
</script>

{#if beta}
  <Button
    href={beta.url}
    size="lg"
    class="min-h-11 h-auto! whitespace-normal text-center text-sm px-4!"
  >
    <Download data-icon="inline-start" />Download for Mac (.dmg, {(beta.size / 1000000).toFixed(1)} MB)
  </Button>
{:else}
  <Button href={repository + '/releases?q=desktop-v'} size="lg" class="h-11">
    Find Desktop on GitHub <ArrowUpRight data-icon="inline-end" />
  </Button>
{/if}
