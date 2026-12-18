<script lang="ts">
  import diagrams from './generated/diagrams.json'
  let { source, index }: { source: string; index: number } = $props()

  // Keep the renderer off the initial page load. Only a newer diagram needs it.
  let changed = $state.raw<{ source: string; svg: string }>()
  const current = $derived(diagrams[index]?.source === source ? diagrams[index] : changed)
  $effect(() => {
    if (diagrams[index]?.source === source) return
    const text = source
    const slot = index
    let active = true
    import('./diagram.mjs')
      .then(({ diagram }) => diagram(text, slot))
      .then((result) => {
        if (active) changed = result
      })
      .catch(() => {
        /* Leave the original source readable if rendering fails. */
      })
    return () => {
      active = false
    }
  })
</script>

{#if current?.source === source}
  <div class="flow" data-roadmap-flow>
    <!-- Only Mermaid 13 SVG from the stricter renderer goes here, never raw Markdown. -->
    {@html current.svg}
  </div>
{:else}
  <pre class="overflow-x-auto rounded-lg bg-muted p-4 text-sm"><code>{source}</code></pre>
{/if}

<style>
  .flow {
    --mermaid-fontFamily: var(--font-sans);
    --mermaid-mainBkg: var(--card);
    --mermaid-nodeBorder: color-mix(in srgb, var(--foreground) 24%, var(--background));
    --mermaid-nodeTextColor: var(--foreground);
    --mermaid-lineColor: var(--signal);
    --mermaid-arrowheadColor: var(--signal);
    display: grid;
    justify-items: center;
    grid-template-columns: minmax(0, 1fr);
    margin-block: 2rem;
    padding-block: 1.5rem;
    border: 1px solid var(--border);
    border-radius: var(--radius);
    background-image: radial-gradient(var(--border) 0.85px, transparent 1px);
    background-size: 16px 16px;
  }
  .flow :global(svg) {
    display: block;
    height: auto;
    max-width: 27rem !important;
  }
  .flow :global(.node rect) {
    rx: 8px;
  }
  .flow :global(.node:first-child rect) {
    stroke: var(--signal);
  }
  @media (prefers-reduced-motion: no-preference) {
    .flow:global(.playing.waiting) :global(.edge) {
      opacity: 0;
    }
    .flow :global(.edge:nth-child(n + 3)) {
      --delay: 0.45s;
    }
    .flow :global(.edge:nth-child(n + 5)) {
      --delay: 0.9s;
    }
    .flow:global(.playing:not(.waiting)) :global(.edge path:not(.marker)) {
      stroke-dasharray: 180;
      animation: connect 0.62s var(--delay, 0s) ease-out backwards;
    }
    .flow:global(.playing:not(.waiting)) :global(.edge .marker) {
      animation: tip 0.15s calc(var(--delay, 0s) + 0.42s) ease-out backwards;
    }
    @keyframes connect {
      from {
        stroke-dashoffset: 180;
      }
    }
    @keyframes tip {
      from {
        opacity: 0;
      }
    }
  }
</style>
