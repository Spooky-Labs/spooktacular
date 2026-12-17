<script lang="ts">
  import { siGithub } from 'simple-icons'
  import { Star } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository } from './links'
  let { stars }: { stars: number | null } = $props()
</script>

<Button
  href={repository}
  variant="outline"
  class="gap-2 px-2.5 max-[380px]:px-1.5 max-[380px]:gap-1.5"
  aria-label={stars === null
    ? 'Star Spooktacular on GitHub'
    : `Star Spooktacular on GitHub, ${stars} ${stars === 1 ? 'star' : 'stars'}`}
>
  <svg data-icon="inline-start" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
    <path d={siGithub.path} />
  </svg>
  <span class="hidden sm:inline">GitHub</span>
  {#if stars !== null}
    <span
      class="flex items-center gap-1.5 border-l pl-2 font-mono text-xs tabular-nums max-[380px]:border-0 max-[380px]:pl-0"
    >
      <Star class="size-3.5 max-[380px]:hidden" aria-hidden="true" strokeWidth={1.8} />
      {stars.toLocaleString('en-US')}
    </span>
  {/if}
</Button>
