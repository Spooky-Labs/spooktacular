<script lang="ts">
  import { RotateCcw } from '@lucide/svelte'
  import { mini, definitions } from './Machines.svelte'

  let { name }: { name: 'Control' | 'recipe' } = $props()
  const run = $derived(name === 'Control')
  const prefix = $derived('workflow-' + name + '-')
  const steps = $derived(
    run
      ? [
          'The CLI sends the request to spookd over XPC.',
          'spookd starts dev with Apple’s Virtualization framework.',
          'The prompt returns. The VM keeps running.',
        ]
      : [
          'The host combines both recipes into runner.json.',
          'The host stages the recipe. The guest runs it at first boot.',
          'The guest unpacks the runner and checks its version.',
        ],
  )
</script>

{#snippet route(d: string, delay: number, duration: number)}
  <path {d} stroke="var(--edge)" opacity=".44" />
  <path
    {d}
    class="transfer-line"
    pathLength="1"
    stroke="var(--signal)"
    stroke-width="2"
    style:--start={delay + 's'}
    style:--duration={duration + 's'}
  />
{/snippet}

{#snippet file(x: number, y: number, text: string)}
  <g transform={'translate(' + x + ' ' + y + ')'}>
    <path
      d="M0 0h14l7 7v19H0ZM14 0v7h7M5 13h11m-11 6h7"
      fill="var(--background)"
      stroke="var(--edge)"
      stroke-width="1.6"
    />
    <text x="34" y="19">{text}</text>
  </g>
{/snippet}

<figure class="study workflow">
  <div class="scene mini-art" data-scene={name}>
    <svg
      viewBox="0 0 640 290"
      width="640"
      height="290"
      role="img"
      aria-label={run
        ? 'spook run dev sends an XPC request to spookd on the Mac. The dev wireframe fills as the VM starts. The shell prompt returns while dev keeps running.'
        : 'The host builds runner.json from two recipes. The guest runs the staged recipe at first boot to install the GitHub Actions runner in the build VM. Registration is a separate step.'}
      fill="none"
      stroke-linejoin="round"
      stroke-linecap="round"
    >
      <defs>
        {@render definitions(import.meta.env.BASE_URL + 'ghost.png', prefix)}
        <pattern id={prefix + 'grid'} width="40" height="20" patternUnits="userSpaceOnUse">
          <path
            d="M0 0 40 20M0 20 40 0"
            stroke="currentColor"
            stroke-opacity=".1"
            stroke-width=".7"
          />
          <path d="M17 10h6m-3 -3v6" stroke="currentColor" stroke-opacity=".22" />
        </pattern>
        <radialGradient id={prefix + 'fade'}>
          <stop offset=".4" stop-color="white" /><stop
            offset="1"
            stop-color="white"
            stop-opacity="0"
          />
        </radialGradient>
        <mask id={prefix + 'mask'}>
          <ellipse cx="320" cy="150" rx="350" ry="165" fill={'url(#' + prefix + 'fade)'} />
        </mask>
        <clipPath id={prefix + 'walls'}><use href={'#' + prefix + 'mini-sides'} /></clipPath>
      </defs>
      <rect
        width="640"
        height="290"
        fill={'url(#' + prefix + 'grid)'}
        mask={'url(#' + prefix + 'mask)'}
      />
      {#if run}
        <g class="shell-window">
          <rect
            x="8"
            y="4"
            width="320"
            height="68"
            rx="9"
            stroke="var(--edge)"
            stroke-opacity=".6"
            fill="var(--background)"
          />
          <text x="23" y="31"><tspan class="accent">spookylabs$</tspan> spook run dev</text>
          <g class="returned">
            <text x="23" y="57" class="accent">spookylabs$</text>
            <path d="M154 44h9v15h-9Z" fill="var(--foreground)" />
          </g>
        </g>
        {@render route('M38 72v34l46 23', 0.35, 0.95)}
        <text x="53" y="103">XPC</text>
        {@render route('M232 207L301 242H339L416 203', 1.35, 0.96)}
        <text x="312" y="202" class="center">Start VM</text>
        <g transform="translate(140 143) scale(.77)">{@render mini(false, true, prefix)}</g>
        <text class="center" x="140" y="274">spookd · host</text>
      {:else}
        {@render file(14, 23, 'macos-arm64.json')}
        {@render file(14, 67, 'github-runner.json')}
        {@render route('M243 36H278V80M266 80H278V109L204 146', 0.1, 0.84)}
        <g class="bundle">
          <rect
            x="21"
            y="146"
            width="192"
            height="55"
            rx="8"
            fill="var(--background)"
            stroke="var(--signal)"
            stroke-width="1.5"
          />
          <text x="39" y="180"><tspan class="accent">{'{}'}</tspan> runner.json</text>
        </g>
        {@render route('M214 173h105l55-27', 1.23, 0.87)}
        <text x="289" y="156" class="center">Disk</text>
        <text x="119" y="274" class="center">Host</text>
        <text x="501" y="31" class="center">VM · build</text>
      {/if}
      <g transform="translate(501 117) scale(.91)">
        {@render mini(true, true, prefix)}
        <!-- Move the same projected lid up through the enclosure. Clip the sides
           to the chassis so the rising edge follows both curved corners. -->
        <g clip-path={'url(#' + prefix + 'walls)'}>
          <g class="level">
            <use href={'#' + prefix + 'mini-sides'} fill="var(--signal)" fill-opacity=".34" />
            <use href={'#' + prefix + 'mini-front'} stroke="var(--signal)" stroke-width="3" />
          </g>
        </g>
        <g class="level">
          <use
            href={'#' + prefix + 'mini-lid'}
            fill="var(--signal)"
            fill-opacity=".12"
            stroke="var(--signal)"
            stroke-width="1.8"
          />
        </g>
      </g>
      <g class="online">
        <circle cx={run ? 409 : 391} cy="267" r="5" fill="var(--signal)" />
        <text x="501" y="274" class="center">{run ? 'dev · running' : 'Runner installed'}</text>
      </g>
    </svg>
    <ol aria-label={run ? 'Start a VM' : 'Install the runner'}>
      {#each steps as step, i}
        <li style:--start={i * 1.55 + 's'}>{step}</li>
      {/each}
    </ol>
  </div>
  <button
    type="button"
    class="replay-scene"
    aria-label={run ? 'Replay guest startup' : 'Replay runner installation'}
    title="Replay animation"
  >
    <RotateCcw size={15} />
  </button>
</figure>
