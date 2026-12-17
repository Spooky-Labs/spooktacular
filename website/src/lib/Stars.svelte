<script lang="ts">
  import { siGithub } from 'simple-icons'
  import { Button } from '$lib/components/ui/button'
  import { repository } from './links'
  let { stars }: { stars: number | null } = $props()
</script>

<Button
  href={repository}
  variant="outline"
  size={stars === null ? 'icon' : 'default'}
  aria-label={stars === null
    ? 'Star Spooktacular on GitHub'
    : `Star Spooktacular on GitHub, ${stars} ${stars === 1 ? 'star' : 'stars'}`}
>
  <svg data-icon="inline-start" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
    <path d={siGithub.path} />
  </svg>
  {#if stars !== null}
    <span class="tabular-nums">{stars.toLocaleString('en-US')}</span>
  {/if}
</Button>
