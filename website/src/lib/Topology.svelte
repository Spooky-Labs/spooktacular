<script lang="ts">
  import { Pause, Play } from '@lucide/svelte'
  import { siApple } from 'simple-icons'
  import { Button } from '$lib/components/ui/button'
  import type { Simulation } from './simulation.svelte'

  let { lab }: { lab: Simulation } = $props()
  // Isometric coordinates. A single route follows each guest's actual simulation state.
  const machines = [{ x: 159 }, { x: 511 }]
  const description = $derived(
    lab.guests
      .slice(0, 2)
      .map((g) => g.name + ' ' + g.state)
      .join(', '),
  )
  function change(index: number) {
    const g = lab.guests[index]
    const action = g.state === 'paused' ? 'resume' : g.state === 'stopped' ? 'run' : 'pause'
    lab.run('spook ' + action + ' ' + g.name)
  }
</script>

<!-- All three machines share a rounded square enclosure, front I/O and recessed base.
     The guests expose the mesh and hidden edges. The host gets solid surfaces. -->
{#snippet mini(wire: boolean, active: boolean)}
  <g class:wire class:inactive={!active}>
    {#if wire}
      <use href="#mini-foot" class="hidden-edge" />
      <use href="#mini-lid" y="66" class="hidden-edge" />
      <path d="M0 -69.8V-3.8M-128 -14V52M128 -14V52" class="hidden-edge" />
      <use
        href="#mini-sides"
        fill="var(--background)"
        fill-opacity=".28"
        stroke="var(--bright)"
        stroke-width="1.7"
      />
      <g class="mesh">
        {#each [16.5, 33, 49.5] as h}
          <use href="#mini-front" y={h} />
        {/each}
        {#each [1, -1] as sign}
          <g transform={'scale(' + sign + ' 1)'}>
            <path d="M137 7V73M128 14V80 M28 64V130M16 68V134" />
            {#each [48, 68, 88, 108] as x}
              <path d={'M' + x + ' ' + (78 - x / 2) + 'v66'} />
            {/each}
          </g>
        {/each}
        <path d="M0 69.8V135.8" />
      </g>
      <use
        href="#mini-lid"
        fill="var(--background)"
        fill-opacity=".64"
        stroke="var(--bright)"
        stroke-width="1.8"
      />
      <use href="#mini-lid" fill="url(#wire-grid)" />
      <g transform="matrix(1 .5 -1 .5 0 0)">
        <rect
          x="-32"
          y="-32"
          width="64"
          height="64"
          fill="var(--foreground)"
          mask="url(#guest-logo)"
        />
      </g>
    {:else}
      <ellipse cx="0" cy="77" rx="113" ry="58" fill="url(#ground)" />
      <use href="#mini-foot" fill="url(#foot)" stroke="#181818" stroke-width=".8" />
      <use href="#mini-sides" fill="url(#alloy)" stroke="var(--rim)" stroke-width=".9" />
      <use href="#mini-sides" fill="url(#bevel)" />
      <use href="#mini-front" y="65" stroke="white" stroke-opacity=".55" stroke-width=".8" />
      <use href="#mini-lid" fill="url(#silver)" stroke="var(--rim)" stroke-width="1.2" />
      <use href="#mini-front" stroke="white" stroke-width="1.6" stroke-opacity=".85" />
      <g transform="matrix(1 .5 -1 .5 0 0)">
        <path
          id="host-logo"
          d={siApple.path}
          transform="scale(2.15) translate(-12 -12)"
          fill="#202020"
        />
      </g>
    {/if}
    <g transform="matrix(1 .5 0 1 -78 72)" class="ports">
      {#each [-41, -21] as x}
        <rect {x} y="-2.9" width="13.5" height="5.8" rx="2.9" />
        <path
          d={'M' + (x + 2.8) + ' 0h7.9'}
          stroke="var(--contact)"
          stroke-width=".95"
          stroke-linecap="round"
        />
      {/each}
      <circle cx="18" cy="0" r="2.7" class="led" />
      <circle cx="36" cy="0" r="3.85" />
    </g>
  </g>
{/snippet}

<div
  class="figure"
  role="group"
  aria-label="Apple Mac mini host with two simulated guests marked by the Spooky Labs ghost. Pause or resume either guest."
>
  <svg class="map" viewBox="0 0 670 460" aria-hidden="true" fill="none" stroke-linejoin="round">
    <defs>
      <pattern id="lattice" width="48" height="24" patternUnits="userSpaceOnUse">
        <path
          d="M0 0 48 24M0 24 48 0"
          stroke="currentColor"
          stroke-opacity=".105"
          stroke-width=".7"
        />
        <path d="M21 12h6m-3 -3v6" stroke="currentColor" stroke-opacity=".22" />
      </pattern>
      <radialGradient id="falloff">
        <stop offset="45%" stop-color="white" /><stop
          offset="100%"
          stop-color="white"
          stop-opacity="0"
        />
      </radialGradient>
      <mask id="field"><ellipse cx="335" cy="235" rx="345" ry="225" fill="url(#falloff)" /></mask>
      <!-- The projected top and front share the same tangent points. -->
      <path
        id="mini-lid"
        d="M-139.6 0A39.6 19.8 0 0 1 -128 -14L-28 -64A39.6 19.8 0 0 1 28 -64L128 -14A39.6 19.8 0 0 1 128 14L28 64A39.6 19.8 0 0 1 -28 64L-128 14A39.6 19.8 0 0 1 -139.6 0Z"
      />
      <path
        id="mini-front"
        d="M-139.6 0A39.6 19.8 0 0 0 -128 14L-28 64A39.6 19.8 0 0 0 28 64L128 14A39.6 19.8 0 0 0 139.6 0"
      />
      <path
        id="mini-sides"
        d="M-139.6 0V66A39.6 19.8 0 0 0 -128 80L-28 130A39.6 19.8 0 0 0 28 130L128 80A39.6 19.8 0 0 0 139.6 66V0A39.6 19.8 0 0 1 128 14L28 64A39.6 19.8 0 0 1 -28 64L-128 14A39.6 19.8 0 0 1 -139.6 0Z"
      />
      <path
        id="mini-foot"
        d="M-103 65Q-102 76 -97 82 A97 48.5 0 0 0 97 82Q102 76 103 65A103 51.5 0 0 1 -103 65Z"
      />
      <pattern id="wire-grid" width="40" height="20" patternUnits="userSpaceOnUse">
        <path d="M0 0 40 20M40 0 0 20" class="mesh" />
      </pattern>
      <linearGradient id="silver" x1="0" y1="0" x2=".87" y2="1">
        <stop stop-color="#fff" /><stop offset=".46" stop-color="#ebebeb" /><stop
          offset="1"
          stop-color="#c6c6c6"
        />
      </linearGradient>
      <linearGradient id="alloy">
        <stop stop-color="#979797" /><stop offset=".035" stop-color="#cecece" />
        <stop offset=".24" stop-color="#c1c1c1" /><stop offset=".407" stop-color="#b8b8b8" />
        <stop offset=".46" stop-color="#c4c4c4" /><stop offset=".49" stop-color="#bcbcbc" />
        <stop offset=".55" stop-color="#939393" /><stop offset=".6" stop-color="#878787" />
        <stop offset=".94" stop-color="#989898" /><stop offset="1" stop-color="#777" />
      </linearGradient>
      <linearGradient id="bevel" x1="0" y1="0" x2="0" y2="1">
        <stop stop-color="#fff" stop-opacity=".15" /><stop
          offset=".6"
          stop-color="#fff"
          stop-opacity="0"
        /><stop offset="1" stop-color="#000" stop-opacity=".13" />
      </linearGradient>
      <linearGradient id="foot">
        <stop stop-color="#151515" /><stop offset=".28" stop-color="#343434" /><stop
          offset=".7"
          stop-color="#101010"
        /><stop offset="1" stop-color="#303030" />
      </linearGradient>
      <radialGradient id="ground">
        <stop stop-opacity=".55" /><stop offset="1" stop-opacity="0" />
      </radialGradient>
      <mask
        id="guest-logo"
        maskUnits="userSpaceOnUse"
        x="-32"
        y="-32"
        width="64"
        height="64"
        style="mask-type:alpha"
      >
        <image
          x="-32"
          y="-32"
          width="64"
          height="64"
          href={import.meta.env.BASE_URL + 'ghost.png'}
          class="chip"
        />
      </mask>
    </defs>
    <rect width="670" height="460" fill="url(#lattice)" mask="url(#field)" />
    {#each machines as m, i}
      {@const running = lab.guests[i].state === 'running'}
      <g class:inactive={!running} transform={i ? 'translate(670 0) scale(-1 1)' : ''}>
        <path
          d="M89 204 44 226V246L160 304H195L256 334M166 304 128 323 115 323 74 343M301 174 335 191V240"
          class="traces"
        />
        <path d="M110 215 73 233 202 297 275 297 M181 218 228 241 237 241 287 266" class="traces" />
        <path d="M159 230V253L224 285H252L298 308" class="connection" />
        <path d="M149 225V258L224 295H252L298 318" class="connection" opacity=".45" />
        <path d="M148 253l11 -5 11 5 -11 5Z" class="led" />
        <path d="m69 343 5 -2 5 2 -5 2Z M39 226l5 -2 5 2 -5 2Z" fill="var(--edge)" />
      </g>
      <g transform={'translate(' + m.x + ' 120) scale(.81)'}>
        {@render mini(true, running)}
      </g>
      <path d={'M' + m.x + ' 38v19'} stroke="var(--edge)" stroke-dasharray="2 3" />
    {/each}
    <g transform="translate(335 263)">
      {@render mini(false, true)}
    </g>
    <g class="captions" text-anchor="middle">
      <text x="335" y="444">Mac mini host · Demo</text>
      {#each machines as m, i}<text x={i ? 571 : 99} y="301">{lab.guests[i].ip}</text>{/each}
    </g>
  </svg>
  {#each machines as m, i}
    {@const g = lab.guests[i]}
    {@const action = g.state === 'running' ? 'Pause' : g.state === 'paused' ? 'Resume' : 'Start'}
    <div class="toggle" style:left={m.x / 6.7 + '%'}>
      <Button
        variant="outline"
        class="min-h-9 gap-2.5 px-3 font-mono shadow-none"
        aria-label={action + ' ' + g.name + ' in demo'}
        title={action + ' ' + g.name + ' in demo'}
        onclick={() => change(i)}
      >
        <span class="light" class:dim={g.state !== 'running'}
        ></span>{g.name}{#if g.state !== 'running'}<span
            class="text-xs text-muted-foreground max-[380px]:sr-only"
          >
            {g.state}
          </span>{/if}
        {#if g.state === 'running'}<Pause fill="currentColor" data-icon="inline-end" />{:else}<Play
            data-icon="inline-end"
          />{/if}
      </Button>
    </div>
  {/each}
  <div class="sr-only">{description}.</div>
</div>

<style>
  .figure {
    position: relative;
    isolation: isolate;
    font-family: var(--font-mono);
    --rim: #aaa;
    --bright: #333;
    --edge: #858585;
  }
  :global(.dark) .figure {
    --rim: #dadada;
    --bright: #e6e6e6;
    --edge: #949494;
  }
  .map {
    width: 100%;
    height: auto;
    overflow: visible;
  }
  .ports {
    --contact: #aaa;
    fill: #171717;
    stroke: #ddd;
    stroke-width: 0.8;
  }
  .wire .ports {
    --contact: var(--edge);
    fill: var(--background);
    stroke: var(--bright);
    stroke-width: 1.4;
  }
  .ports .led {
    stroke: #343434;
    stroke-width: 1;
  }
  .mesh,
  .hidden-edge {
    stroke: var(--bright);
    stroke-opacity: 0.36;
    stroke-width: 1;
  }
  .hidden-edge {
    stroke-dasharray: 4 5;
    stroke-opacity: 0.45;
  }
  .wire.inactive {
    opacity: 0.62;
  }
  .connection {
    stroke: var(--signal);
    stroke-width: 2;
  }
  .led {
    fill: var(--signal);
  }
  .traces {
    stroke: var(--edge);
    opacity: 0.54;
  }
  .inactive .connection,
  .inactive .led {
    --signal: var(--edge);
    stroke-dasharray: 4 6;
  }
  .inactive .led {
    opacity: 0.5;
  }
  .chip {
    image-rendering: pixelated;
  }
  .captions {
    fill: var(--muted-foreground);
    font-size: clamp(15px, 2.65cqw, 19px);
    font-weight: 500;
    paint-order: stroke;
    stroke: var(--background);
    stroke-width: 6;
    stroke-linejoin: round;
  }
  .toggle {
    position: absolute;
    top: 3.5%;
    transform: translate(-50%, -50%);
  }
  .light {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--signal);
  }
  .light.dim {
    background: var(--muted-foreground);
  }
  .toggle :global(svg) {
    height: 12px;
    width: 12px;
  }
  .toggle :global(button:hover) {
    border-color: var(--signal);
  }
  @media (max-width: 560px) {
    .captions {
      font-size: 21px;
    }
    .toggle :global(button) {
      height: 36px;
      gap: 0.4rem;
      padding: 0 0.55rem;
      font-size: 12px;
    }
  }
</style>
