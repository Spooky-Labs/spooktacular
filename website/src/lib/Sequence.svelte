<script lang="ts">
  import { RotateCcw } from '@lucide/svelte'
  import { mini, definitions } from './Machines.svelte'

  type Step = [direction: 'local' | 'out' | 'in' | 'guest', text: string]
  const paths: Record<string, Step[]> = {
    Job: [
      ['local', 'Stage files on stopped disk'],
      ['out', 'Start VM  ·  spook run'],
      ['guest', 'Account ready  ·  run Bash'],
    ],
    Access: [
      ['local', 'spook ps  ·  VM running'],
      ['local', 'spook ip  ·  reserved IP'],
      ['out', 'Your SSH client  ·  optional'],
    ],
    Shutdown: [
      ['out', 'spook stop  ·  requestStop()'],
      ['guest', 'macOS may ask you to confirm'],
      ['in', 'guestDidStop  ·  VM stopped'],
    ],
  }
  let { name, label }: { name: string; label: string } = $props()
  const prefix = $derived('seq-' + name + '-')
</script>

<figure class="study sequence">
  <svg
    class="scene mini-art"
    data-scene={name}
    viewBox="0 0 640 350"
    width="640"
    height="350"
    role="img"
    aria-label={label}
    fill="none"
    stroke-linejoin="round"
    stroke-linecap="round"
  >
    <defs>
      {@render definitions(import.meta.env.BASE_URL + 'ghost.png', prefix)}
      <pattern id={prefix + 'grid'} width="36" height="18" patternUnits="userSpaceOnUse">
        <path
          d="M0 0 36 18M0 18 36 0"
          stroke="currentColor"
          stroke-opacity=".09"
          stroke-width=".7"
        />
      </pattern>
      <linearGradient id={prefix + 'fade'} x2="0" y2="1">
        <stop stop-color="white" stop-opacity="0" />
        <stop offset=".4" stop-color="white" />
        <stop offset="1" stop-color="white" stop-opacity="0" />
      </linearGradient>
      <mask id={prefix + 'mask'}>
        <rect width="640" height="180" fill={'url(#' + prefix + 'fade)'} />
      </mask>
    </defs>
    <rect
      width="640"
      height="180"
      mask={'url(#' + prefix + 'mask)'}
      fill={'url(#' + prefix + 'grid)'}
    />
    <g transform="translate(112 56) scale(.7)">{@render mini(false, true, prefix)}</g>
    <g transform="translate(528 56) scale(.7)">
      <g class:power-off={name === 'Shutdown'}>{@render mini(true, true, prefix)}</g>
    </g>
    <text x="112" y="178">Mac mini</text>
    <text x="528" y="178">Guest VM</text>
    <path d="M112 190V335M528 190V335" stroke="var(--edge)" opacity=".6" stroke-dasharray="3 5" />
    {#each paths[name] as [direction, text], i}
      {@const local = direction === 'local' || direction === 'guest'}
      {@const reverse = direction === 'in' || direction === 'guest'}
      {@const path = local ? 'M112 -12H78a12 12 0 0 0 0 24H112' : 'M112 0H528'}
      <g transform={'translate(0 ' + (229 + i * 50) + ')'} style:--delay={0.35 + i * 1.22 + 's'}>
        <g transform={reverse ? 'translate(640 0) scale(-1 1)' : undefined}>
          <path d={path} stroke="var(--edge)" opacity=".45" stroke-width="1.4" />
          <path class="flow" d={path} pathLength="1" stroke="var(--signal)" stroke-width="2.2" />
          <circle class="origin" cx="112" cy={local ? -12 : 0} r="4.5" fill="var(--signal)" />
          <path
            class="destination"
            transform={local ? 'translate(112 12)' : 'translate(528 0)'}
            d="M-10 -6L0 0l-10 6"
            stroke="var(--signal)"
            stroke-width="2.6"
          />
        </g>
        <text
          class="step-name"
          x="320"
          y={local ? 5 : -10}
          stroke="var(--background)"
          stroke-width="6"
          paint-order="stroke"
        >
          {text}
        </text>
      </g>
    {/each}
  </svg>
  <button
    type="button"
    aria-label="Replay {name.toLowerCase()} sequence"
    title="Replay animation"
    class="replay-scene"
  >
    <RotateCcw size={15} />
  </button>
</figure>
