<script lang="ts">
  import { RotateCcw } from '@lucide/svelte'
  import { mini, definitions } from './Machines.svelte'
  let { label }: { label: string } = $props()
</script>

{#snippet plate(writable: boolean)}
  <g
    stroke={writable ? 'var(--signal)' : 'var(--edge)'}
    stroke-width="1.6"
    fill="var(--background)"
  >
    <path d="M-86 0v12l86 43 86-43V0" />
    <path d="M0-43 86 0 0 43-86 0Z" />
    <path d="M0 43v12m13-11 17-8" />
    {#if writable}
      <path d="M0-43 86 0 0 43-86 0Z" fill="var(--signal)" fill-opacity=".12" />
      <path d="m-14 0 14 7 14-7m-14 7v-21" fill="none" stroke-width="3" />
    {:else}
      <path d="M-56 0 0-28 56 0 0 28Z" stroke-dasharray="3 5" />
    {/if}
  </g>
{/snippet}

<figure class="study sequence">
  <svg
    class="scene mini-art"
    data-scene="Layers"
    viewBox="0 0 640 378"
    width="640"
    height="378"
    role="img"
    aria-label={label}
    fill="none"
    stroke-linejoin="round"
    stroke-linecap="round"
  >
    <defs>{@render definitions(import.meta.env.BASE_URL + 'ghost.png', 'layers-')}</defs>
    <g transform="translate(320 66) scale(.8)">{@render plate(false)}</g>
    <text x="320" y="137">Template</text>
    {#each [130, 510] as x, i}
      {@const route = 'M320 152v17Q320 187 ' + (i ? 338 : 302) + ' 187H' + x + 'v64'}
      <path d={route} stroke="var(--edge)" stroke-dasharray="3 6" />
      <path
        class="flow"
        d={route}
        stroke="var(--signal)"
        stroke-width="2"
        pathLength="1"
        style:--delay={i * 0.35 + 's'}
      />
      <g transform={'translate(' + x + ' 268)'}>
        <g class="layer-copy" style:--delay={0.75 + i * 0.35 + 's'}>{@render plate(false)}</g>
        <g transform="translate(0 -52)">
          <g class="layer-write" style:--delay={1.7 + i * 0.65 + 's'}>{@render plate(true)}</g>
        </g>
        <g transform="translate(0 -181) scale(.62)">{@render mini(true, true, 'layers-')}</g>
        <text y="88">{i ? 'Clone B' : 'Clone A'}</text>
      </g>
    {/each}
    <text x="320" y="224" style="fill:var(--signal)">Writes</text>
    <text x="320" y="278">Base copy</text>
  </svg>
  <button
    type="button"
    aria-label="Replay disk layers"
    title="Replay animation"
    class="replay-scene"
  >
    <RotateCcw size={15} />
  </button>
</figure>
