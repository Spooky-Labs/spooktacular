<script lang="ts">
  import { ArrowDown, Expand, RotateCcw, X } from '@lucide/svelte'
  import { Button } from './components/ui/button'
  import * as Tabs from './components/ui/tabs'
  import diagrams from './generated/diagrams.json'
  import Scene from './Scene.svelte'
  import { trace } from './trace'

  type MapEntry = { source: string; heading: string; id: string; checks: number }
  let { maps }: { maps: MapEntry[] } = $props()
  let selected = $state('0')
  let modal: HTMLDialogElement
  let enlarged = $state(false)
  let replay = $state(0)
  const index = $derived(maps[Number(selected)] ? Number(selected) : 0)
  const item = $derived(maps[index])
  const caption = (s: string, key: string) =>
    s.match(new RegExp('^\\s*' + key + ':\\s*(.+)', 'm'))?.[1]
  const label = (entry: MapEntry, i: number) =>
    caption(entry.source, 'accTitle') || 'Plan ' + (i + 1)
  const scenes: Record<string, string> = { installs: 'stack', ebs: 'disks', ci: 'preflight' }
  const illustration = $derived(scenes[label(item, index).toLowerCase()] ?? 'host')
  const heading = $derived(item.heading.replace(/^\d+\.\s*/, '') || label(item, index))
  let changed = $state.raw<{ source: string; svg: string }>()
  const current = $derived(diagrams[index]?.source === item.source ? diagrams[index] : changed)
  $effect(() => {
    const text = item.source
    const slot = index
    if (diagrams[slot]?.source === text) return
    let active = true
    import('./diagram.mjs')
      .then(({ diagram }) => diagram(text, slot))
      .then((result) => {
        if (active) changed = result
      })
      .catch(() => {
        /* Keep the source readable when a new graph cannot be rendered. */
      })
    return () => {
      active = false
    }
  })

  let tabList = $state<HTMLDivElement | null>(null)
  type Link = { tab: number; left: number; top: number; width: number; height: number }
  let regions = $state.raw<Link[]>([])
  // A subgraph ID matches the detail diagram's accTitle. Position native
  // buttons from Mermaid's viewBox so the click targets scale with the SVG.
  function trackLinks(node: HTMLElement) {
    const svg = node.querySelector('svg')
    if (!svg || index !== 0) return []
    const { width, height } = svg.viewBox.baseVal
    const links: Link[] = []
    for (const cluster of svg.querySelectorAll<SVGGElement>('.cluster[data-id]')) {
      const tab = maps.findIndex((m, j) => label(m, j).toLowerCase() === cluster.dataset.id)
      const rect = cluster.querySelector('rect')
      if (tab <= 0 || !rect) continue
      links.push({
        tab,
        left: rect.x.baseVal.value / width,
        top: rect.y.baseVal.value / height,
        width: rect.width.baseVal.value / width,
        height: rect.height.baseVal.value / height,
      })
    }
    return links
  }

  function explore(tab: number) {
    if (enlarged) modal.close()
    selected = String(tab)
    tabList
      ?.querySelectorAll<HTMLButtonElement>('[role="tab"]')
      [tab]?.focus({ preventScroll: true })
  }
  function view(node: HTMLElement) {
    regions = trackLinks(node)
    // Start with the release and the central track in view on narrow phones.
    const frame = node.closest<HTMLElement>('.viewport')
    if (frame && regions.length) frame.scrollLeft = (frame.scrollWidth - frame.clientWidth) / 2
    const motion = matchMedia('(prefers-reduced-motion: reduce)')
    if (motion.matches || !('IntersectionObserver' in window)) return
    let stop: (() => void) | undefined
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return
        observer.disconnect()
        if (!motion.matches) stop = trace(node)
      },
      { threshold: 0.15 },
    )
    observer.observe(node)
    const cancel = () => stop?.()
    motion.addEventListener('change', cancel)
    return {
      destroy() {
        observer.disconnect()
        cancel()
        motion.removeEventListener('change', cancel)
      },
    }
  }
</script>

{#snippet drawing()}
  {#if current?.source === item.source}
    {#key current.svg + replay}
      <div class="flow" data-roadmap-flow use:view>
        <!-- Only Mermaid 13 SVG from the stricter renderer, never raw Markdown. -->
        {@html current.svg}
        {#if !index}
          {#each regions as area}
            {#if maps[area.tab]}
              <button
                class="track-link"
                aria-label={'Explore ' + label(maps[area.tab], area.tab)}
                onclick={() => explore(area.tab)}
                style:left={area.left * 100 + '%'}
                style:top={area.top * 100 + '%'}
                style:width={area.width * 100 + '%'}
                style:height={area.height * 100 + '%'}
              >
              </button>
            {/if}
          {/each}
        {/if}
      </div>
    {/key}
  {:else}
    <pre class="max-w-full overflow-auto rounded-lg bg-muted p-4 text-sm"><code>{item.source}</code
      ></pre>
  {/if}
{/snippet}

<div class="mb-12 min-w-0 overflow-hidden rounded-xl border">
  <Tabs.Root
    value={String(index)}
    onValueChange={(value) => {
      selected = value
    }}
    class="gap-0"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 border-b px-3 py-3 sm:px-5">
      <Tabs.List bind:ref={tabList} aria-label="Roadmap view" class="max-w-full">
        {#each maps as entry, i}
          <Tabs.Trigger value={String(i)} class="px-2 sm:px-4">
            {label(entry, i)}
          </Tabs.Trigger>
        {/each}
      </Tabs.List>
      <div class="hidden items-center gap-1 sm:flex">
        <Button variant="ghost" size="sm" class="motion-reduce:hidden" onclick={() => replay++}>
          <RotateCcw data-icon="inline-start" />Replay
        </Button>
        <Button
          variant="ghost"
          size="icon-sm"
          aria-label="Expand diagram"
          onclick={() => {
            enlarged = true
            modal.showModal()
          }}
        >
          <Expand />
        </Button>
      </div>
    </div>
    {#each maps as entry, i}
      <Tabs.Content value={String(i)} class="min-w-0">
        {#if i === index}
          <div class="panel">
            <div class="context">
              {#key replay}
                <div class="art"><Scene name={illustration} restoreFirst class="playing" /></div>
              {/key}
              <div>
                <p class="eyebrow">
                  {index
                    ? 'Proposed · ' +
                      String(index).padStart(2, '0') +
                      ' / ' +
                      String(maps.length - 1).padStart(2, '0')
                    : 'Proposed work'}
                </p>
                <h2>{heading}</h2>
                <p class="mt-3 text-base leading-relaxed text-muted-foreground">
                  {caption(entry.source, 'accDescr') ?? ''}
                </p>
                {#if entry.id}
                  <a class="sub-link mt-5" href={'#' + entry.id}>
                    {entry.checks ? 'View ' + entry.checks + ' checks' : 'Read the plan'}
                    <ArrowDown aria-hidden="true" />
                  </a>
                {/if}
              </div>
            </div>
            <div class="canvas" class:overview={index === 0}>
              <div class="viewport">
                {#if !enlarged}{@render drawing()}{/if}
              </div>
              <div class="order-first flex items-center justify-end gap-1 px-3 pb-3 sm:hidden">
                {#if !index && regions.length}<span class="mr-auto text-xs text-muted-foreground">
                    Swipe to explore
                  </span>{/if}
                <Button
                  variant="outline"
                  size="sm"
                  class="motion-reduce:hidden"
                  onclick={() => replay++}
                >
                  <RotateCcw />Replay
                </Button>
                <Button
                  variant="outline"
                  size="sm"
                  onclick={() => {
                    enlarged = true
                    modal.showModal()
                  }}
                >
                  <Expand />Expand
                </Button>
              </div>
            </div>
          </div>
        {/if}
      </Tabs.Content>
    {/each}
  </Tabs.Root>
</div>

<dialog
  bind:this={modal}
  aria-label={heading}
  onclose={() => (enlarged = false)}
  class="m-auto w-[96vw] max-w-6xl rounded-xl border bg-background text-foreground backdrop:bg-black/60"
>
  <div class="sticky top-0 z-10 flex items-center justify-between gap-3 border-b bg-background p-4">
    <strong>{heading}</strong>
    <div class="flex items-center gap-2">
      <Button
        variant="ghost"
        size="icon"
        aria-label="Replay full diagram"
        class="motion-reduce:hidden"
        onclick={() => replay++}
      >
        <RotateCcw />
      </Button>
      <Button
        variant="outline"
        size="icon"
        aria-label="Close diagram"
        onclick={() => modal.close()}
      >
        <X />
      </Button>
    </div>
  </div>
  <div class="canvas overflow-auto" class:overview={index === 0}>
    {#if enlarged}{@render drawing()}{/if}
  </div>
</dialog>

<style>
  .panel {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
  }
  .context {
    display: grid;
    align-content: center;
    padding: 1.55rem;
    gap: 1.5rem;
  }
  .art {
    display: block;
    max-width: 17rem;
  }
  .eyebrow {
    margin-bottom: 0.75rem;
  }
  h2 {
    font-size: clamp(1.4rem, 2vw, 1.85rem);
    letter-spacing: -0.04em;
    line-height: 1.12;
    font-weight: 590;
    text-wrap: balance;
  }
  .canvas {
    background-image: radial-gradient(var(--border) 0.8px, transparent 1px);
    background-size: 16px 16px;
    padding: 1rem 0.25rem;
    min-width: 0;
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    align-content: center;
    border-top: 1px solid var(--border);
  }
  .track-link {
    cursor: pointer;
    position: absolute;
    border-radius: 12px;
    transition:
      background-color 0.18s,
      box-shadow 0.18s;
  }
  .track-link:hover,
  .track-link:focus-visible {
    background: color-mix(in srgb, var(--signal) 5%, transparent);
    box-shadow: inset 0 0 0 1.5px var(--signal);
  }
  .track-link::after {
    content: '↗';
    color: var(--signal);
    position: absolute;
    top: 2.8%;
    right: 5%;
    font-size: 0.95rem;
  }
  .viewport {
    overflow-x: auto;
    scroll-snap-type: x proximity;
  }
  .track-link {
    scroll-snap-align: center;
  }
  .flow {
    position: relative;
    --mermaid-fontFamily: var(--font-sans);
    --mermaid-mainBkg: var(--card);
    --mermaid-nodeBorder: color-mix(in srgb, var(--foreground) 27%, var(--background));
    --mermaid-nodeTextColor: var(--foreground);
    --mermaid-lineColor: var(--signal);
    --mermaid-arrowheadColor: var(--signal);
    --mermaid-clusterBkg: color-mix(in srgb, var(--background) 90%, transparent);
    --mermaid-clusterBorder: var(--border);
    --mermaid-titleColor: var(--muted-foreground);
    --mermaid-flowchartEdgeLabelBackground: var(--background);
    --mermaid-flowchartEdgeLabelColor: var(--foreground);
    margin: auto;
    width: 100%;
    max-width: 31rem;
  }
  .overview .flow {
    min-width: 34rem;
    max-width: 48rem;
  }
  .flow :global(svg) {
    display: block;
    height: auto;
    max-width: 100% !important;
  }
  .flow :global(.node rect) {
    rx: 7px;
  }
  .flow :global(.cluster rect) {
    rx: 12px;
    stroke-dasharray: 4 3;
    stroke-width: 1.25;
  }
  .flow :global(.cluster-label),
  .flow :global(.edgeLabel text) {
    font: 500 12px var(--font-mono);
    letter-spacing: 0.055em;
  }
  .flow :global(.edgeLabel rect) {
    stroke: var(--border);
  }
  .flow :global(.node.start) {
    --mermaid-mainBkg: var(--foreground);
    --mermaid-nodeTextColor: var(--background);
  }
  .flow :global(.node.start :is(path, rect)) {
    fill: var(--foreground);
    stroke: var(--foreground);
  }
  .flow :global(.node.start text) {
    fill: var(--background);
    font-family: var(--font-mono);
  }
  .flow :global(.node.goal :is(path, rect)) {
    fill: color-mix(in srgb, var(--signal) 8%, var(--background));
    stroke: var(--signal);
  }
  .flow :global(.node.goal text) {
    fill: var(--signal);
    font-weight: 560;
  }
  .flow :global(.node.hold rect) {
    stroke-dasharray: 4 3;
  }
  dialog .flow {
    min-width: 27rem;
    max-width: 35rem;
  }
  dialog .overview .flow {
    min-width: 42rem;
    max-width: 66rem;
  }
  @media (max-width: 639px) {
    .context {
      grid-template-columns: 1fr;
      gap: 0.75rem;
      padding: 1.25rem;
    }
    .art {
      width: 9rem;
      margin: auto;
    }
    .panel .canvas {
      padding-inline: 0;
    }
    .canvas:not(.overview) .flow {
      min-width: 0;
    }
  }
  @media (min-width: 640px) {
    .context {
      grid-template-columns: 1fr 1.4fr;
      align-items: center;
    }
    .canvas {
      padding: 1.75rem 1rem;
    }
  }
  @media (min-width: 960px) {
    .panel {
      grid-template-columns: minmax(270px, 32%) minmax(0, 1fr);
    }
    .context {
      grid-template-columns: 1fr;
      padding: clamp(1.5rem, 2.7vw, 2.5rem);
    }
    .panel .canvas {
      border-top: none;
      border-left: 1px solid var(--border);
      min-height: 32rem;
    }
    .flow :global(svg) {
      max-height: 34rem;
    }
    dialog .flow :global(svg) {
      max-height: none;
    }
  }
</style>
