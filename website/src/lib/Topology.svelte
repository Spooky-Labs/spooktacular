<script lang="ts">
  import { Pause, Play } from '@lucide/svelte'
  import { mini, definitions } from './Machines.svelte'
  import { RotateCcw } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import type { Simulation } from './simulation.svelte'

  let { lab }: { lab: Simulation } = $props()
  // Isometric coordinates. A single route follows each guest's actual simulation state.
  const machines = [{ x: 159 }, { x: 511 }]
  let cycle = $state(0)
  const description = $derived(
    lab.guests
      .slice(0, 2)
      .map((g) => [g.name, g.state, g.state === 'running' ? g.ip : '', '64 GiB disk'].join(' '))
      .join(', '),
  )
  function change(index: number) {
    const g = lab.guests[index]
    const action = g.state === 'paused' ? 'resume' : g.state === 'stopped' ? 'run' : 'pause'
    lab.run('spook ' + action + ' ' + g.name)
  }
</script>

<div
  class="figure"
  role="group"
  aria-label="Apple Mac mini host with two simulated guests marked by the Spooky Labs ghost. Pause or resume either guest."
>
  {#key cycle}
    <svg
      class="map mini-art"
      viewBox="0 0 670 460"
      aria-hidden="true"
      fill="none"
      stroke-linejoin="round"
    >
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
        {@render definitions(import.meta.env.BASE_URL + 'ghost.png')}
        <clipPath id="scan">
          <rect class="reveal" x="-143" y="-72" width="286" height="212" />
        </clipPath>
      </defs>
      <rect width="670" height="460" fill="url(#lattice)" mask="url(#field)" />
      {#each machines as m, i}
        {@const running = lab.guests[i].state === 'running'}
        <g
          class="circuit"
          class:inactive={!running}
          transform={i ? 'translate(670 0) scale(-1 1)' : ''}
        >
          <path d="M89 204 44 226V246L160 304H195L256 334M301 174 335 191V240" class="traces" />
          <path
            d="M110 215 73 233 202 297 275 297 M181 218 228 241 237 241 287 266"
            class="traces"
          />
          <path d="M159 230V253L224 285H252L298 308" pathLength="1" class="connection" />
          <path
            d="M149 225V258L224 295H252L298 318"
            pathLength="1"
            class="connection"
            opacity=".45"
          />
          <path d="M148 253l11 -5 11 5 -11 5Z" class="led" />
          <path d="M39 226l5 -2 5 2 -5 2Z" fill="var(--edge)" />
        </g>
      {/each}
      <g transform="translate(335 263)">
        <g class="hardware">{@render mini(false)}</g>
      </g>
      {#each machines as m, i}
        <g transform={'translate(' + m.x + ' 120)'}>
          <g class="vm" style:--dx={335 - m.x + 'px'}>
            <g clip-path="url(#scan)">{@render mini(true, lab.guests[i].state === 'running')}</g>
          </g>
        </g>
        <path class="pin" d={'M' + m.x + ' 38v19'} stroke="var(--edge)" stroke-dasharray="2 3" />
      {/each}
      <g class="captions" text-anchor="middle">
        <text class="host-label" x="335" y="444">Mac mini host · Demo</text>
        {#each lab.guests.slice(0, 2) as g, i}
          <g transform={'translate(' + (i ? 571 : 99) + ' 301)'}>
            <text class="ip">{g.state === 'running' ? g.ip : g.state}</text>
            <g class="disk">
              <g
                transform="translate(-52 25)"
                fill="var(--background)"
                stroke="var(--edge)"
                stroke-width="1.6"
              >
                <path d="M-12 0v13c0 6 24 6 24 0V0" />
                <ellipse rx="12" ry="4.4" /><path d="M-12 7c0 6 24 6 24 0" />
              </g>
              <text x="13" y="38">64 GiB</text>
            </g>
          </g>
        {/each}
      </g>
    </svg>
  {/key}
  <button
    class="repeat"
    type="button"
    aria-label="Replay VM animation"
    title="Replay VM animation"
    onclick={() => cycle++}
  >
    <RotateCcw class="size-4" />
  </button>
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
  .captions {
    fill: var(--muted-foreground);
    font-size: clamp(15px, 2.65cqw, 19px);
    font-weight: 500;
    paint-order: stroke;
    stroke: var(--background);
    stroke-width: 6;
    stroke-linejoin: round;
  }
  .vm {
    transform: scale(0.81);
  }
  .repeat {
    position: absolute;
    top: 3.5%;
    left: 50%;
    transform: translate(-50%, -50%);
    padding: 10px;
    color: var(--muted-foreground);
    border-radius: 50%;
    cursor: pointer;
  }
  .repeat:hover {
    color: var(--foreground);
    background: var(--muted);
  }
  @media (prefers-reduced-motion: reduce) {
    .repeat {
      display: none;
    }
  }
  @media (prefers-reduced-motion: no-preference) {
    .hardware {
      animation: descend 1.35s 1.5s cubic-bezier(0.45, 0, 0.18, 1) backwards;
    }
    .reveal {
      animation: scan 1s 0.42s ease-in-out backwards;
    }
    .vm {
      animation: split 1.35s 1.5s cubic-bezier(0.45, 0, 0.18, 1) backwards;
    }
    .circuit,
    .host-label,
    .pin {
      animation: appear 0.4s 2.55s backwards;
    }
    .connection {
      animation: connect 0.75s 2.72s ease-out backwards;
    }
    .circuit .led {
      animation: appear 0.22s 3.18s backwards;
    }
    .ip {
      animation: appear 0.38s 3.37s backwards;
    }
    .disk {
      animation: attach 0.5s 3.75s ease-out backwards;
    }
    .repeat {
      animation: appear 0.32s 4s backwards;
    }
    .toggle {
      animation: appear 0.38s 2.55s backwards;
    }
    .toggle:focus-within,
    .repeat:focus-visible {
      animation: none;
    }
    @keyframes descend {
      from {
        transform: translateY(-66px);
      }
    }
    @keyframes scan {
      from {
        transform: translateY(-215px);
      }
    }
    @keyframes split {
      from {
        transform: translate(var(--dx), 77px) scale(1);
      }
    }
    @keyframes connect {
      from {
        stroke-dasharray: 1;
        stroke-dashoffset: -1;
      }
      to {
        stroke-dasharray: 1;
        stroke-dashoffset: 0;
      }
    }
    @keyframes appear {
      from {
        opacity: 0;
      }
    }
    @keyframes attach {
      from {
        opacity: 0;
        transform: translateY(10px);
      }
    }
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
