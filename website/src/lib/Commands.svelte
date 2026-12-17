<script lang="ts">
  import { shellPrompt } from './scenario'
  import { onDestroy } from 'svelte'
  import { Check, Copy } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  let { lines }: { lines: string[] } = $props()
  let copied = $state('')
  let failed = $state('')
  let timer: ReturnType<typeof setTimeout>
  let request = 0

  function resetCopy() {
    request++
    clearTimeout(timer)
    copied = ''
    failed = ''
  }
  onDestroy(resetCopy)

  async function copy(text: string) {
    resetCopy()
    const current = request
    try {
      await navigator.clipboard.writeText(text)
      if (current !== request) return
      copied = text
      timer = setTimeout(() => (copied = ''), 2000)
    } catch {
      if (current === request) failed = text
    }
  }
</script>

<div class="divide-y rounded-lg border bg-muted/35">
  {#each lines as text (text)}
    <div class="@container flex items-center gap-3 py-1 pr-1.5 pl-4">
      <div class="min-w-0 flex-1 py-2 font-mono text-[0.8125rem] leading-5 sm:text-sm">
        <span class="text-signal select-none @max-sm:block" aria-hidden="true">{shellPrompt}</span>
        <code class="text-[1em] [overflow-wrap:anywhere] select-all">
          {text}
        </code>
        {#if failed === text}
          <p class="mt-1 text-sm text-muted-foreground" role="alert">
            Clipboard unavailable. Select the command and copy it manually.
          </p>
        {/if}
      </div>
      <Button
        variant="ghost"
        size="icon-lg"
        class="[@media(scripting:none)]:hidden"
        aria-label={'Copy ' + text}
        title={copied === text ? 'Copied' : 'Copy command'}
        onclick={() => copy(text)}
      >
        {#if copied === text}
          <Check class="text-signal" aria-hidden="true" />
        {:else}
          <Copy aria-hidden="true" />
        {/if}
      </Button>
    </div>
  {/each}
</div>
<span class="sr-only" role="status">{copied ? 'Copied ' + copied : ''}</span>
