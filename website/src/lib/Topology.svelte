<script lang="ts">
  import { onMount } from 'svelte'
  import { Pause, Play, RotateCcw } from '@lucide/svelte'
  import { Slider } from '$lib/components/ui/slider'
  import { Button } from '$lib/components/ui/button'
  import { mini, definitions } from './Machines.svelte'
  import GuestEditor from './GuestEditor.svelte'

  const guests = $state([
    { name: 'dev', x: 159, ip: '192.168.65.10', disk: 64 },
    { name: 'build', x: 511, ip: '192.168.64.10', disk: 64 },
  ])
  // The static page shows the finished layout. One hundred steps per guest.
  let position = $state(200)
  let mounted = $state(false)
  let playing = $state(false)
  let frame = 0
  const phase = (t: number, from: number, to: number) =>
    Math.max(0, Math.min(1, (t - from) / (to - from)))
  const smooth = (t: number) => t * t * (3 - 2 * t)
  const hostY = $derived(197 + 66 * smooth(phase(position, 20, 76)))
  const machines = $derived(
    guests.map((guest, i) => {
      const t = position - i * 100
      const lift = smooth(phase(t, 20, 79))
      const x = 335 + (guest.x - 335) * lift
      const y = hostY + (120 - hostY) * lift - 42 * Math.sin(Math.PI * lift)
      return {
        ...guest,
        t,
        lift,
        transform: `translate(${x} ${y}) scale(${1 - 0.19 * lift})`,
        scan: phase(t, 0, 24),
        connection: phase(t, 74, 93),
        label: phase(t, 85, 100),
      }
    }),
  )
  const progressText = $derived(
    position === 0
      ? 'Mac mini only'
      : position === 100
        ? 'One VM'
        : position === 200
          ? 'Two VMs'
          : position < 100
            ? `First VM, ${position}%`
            : `Second VM, ${position - 100}%`,
  )
  const summary = $derived(
    machines
      .filter((m) => m.label === 1)
      .map((m) => `${m.name} at ${m.ip}, ${m.disk} GiB disk`)
      .join('. '),
  )

  function stop() {
    cancelAnimationFrame(frame)
    playing = false
  }
  function scrub(value: number) {
    stop()
    position = value
  }
  function animate(from: number, to: number) {
    stop()
    position = from
    if (matchMedia('(prefers-reduced-motion: reduce)').matches || from === to) {
      position = to
      return
    }
    playing = true
    const start = performance.now()
    const duration = Math.abs(to - from) * 22
    function tick(now: number) {
      const fraction = phase(now - start, 0, duration)
      position = Math.round(from + (to - from) * fraction)
      if (fraction < 1) frame = requestAnimationFrame(tick)
      else playing = false
    }
    frame = requestAnimationFrame(tick)
  }
  onMount(() => {
    mounted = true
    const motion = matchMedia('(prefers-reduced-motion: reduce)')
    const finish = () => {
      if (motion.matches && playing) scrub(200)
    }
    motion.addEventListener('change', finish)
    animate(0, 200)
    return () => {
      stop()
      motion.removeEventListener('change', finish)
    }
  })
</script>

<div id="layout" role="group" aria-label="Mac mini and virtual machines" class="scroll-mt-24">
  <div class="figure">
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

        {#each machines as m, i}
          <clipPath id={'scan-' + i}>
            <rect x="-143" y={140 - 212 * m.scan} width="286" height={212 * m.scan} />
          </clipPath>
        {/each}
      </defs>
      <rect width="670" height="460" fill="url(#lattice)" mask="url(#field)" />
      {#each machines as m, i}
        <g
          class="circuit"
          opacity={phase(m.t, 70, 78)}
          style:--offset={m.connection - 1}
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
          <path d="M148 253l11 -5 11 5 -11 5Z" class="led" opacity={m.connection} />
          <path d="M39 226l5 -2 5 2 -5 2Z" fill="var(--edge)" />
        </g>
      {/each}

      <g transform={`translate(335 ${hostY})`}>{@render mini(false)}</g>
      {#each machines as m, i}
        <g class="vm" transform={m.transform} opacity={Math.min(1, m.scan * 2)}>
          <g clip-path={'url(#scan-' + i + ')'}>{@render mini(true)}</g>
        </g>
        <path
          opacity={m.label}
          d={'M' + m.x + ' 38v19'}
          stroke="var(--edge)"
          stroke-dasharray="2 3"
        />
      {/each}
      <g class="captions" text-anchor="middle">
        <text x="335" y={hostY + 181}>Mac mini host</text>
        {#each machines as m, i}
          <g opacity={m.label} transform={'translate(' + (i ? 571 : 99) + ' 301)'}>
            <text>{m.ip}</text>
            <g opacity={phase(m.t, 90, 100)} transform={'translate(0 ' + (1 - m.label) * 10 + ')'}>
              <g
                transform="translate(-52 25)"
                fill="var(--background)"
                stroke="var(--edge)"
                stroke-width="1.6"
              >
                <path d="M-12 0v13c0 6 24 6 24 0V0" />
                <ellipse rx="12" ry="4.4" /><path d="M-12 7c0 6 24 6 24 0" />
              </g>
              <text x="13" y="38">{m.disk} GiB</text>
            </g>
          </g>
        {/each}
      </g>
    </svg>

    {#each machines as m, i}
      {#if m.label > 0}
        <div class="toggle" style:left={m.x / 6.7 + '%'} style:opacity={m.label}>
          {#if mounted}
            <GuestEditor
              name={m.name}
              ip={m.ip}
              disk={m.disk}
              otherIP={guests[1 - i].ip}
              save={(ip, disk) => {
                guests[i].ip = ip
                guests[i].disk = disk
              }}
            />
          {:else}
            <span class="font-mono text-sm">{m.name}</span>
          {/if}
        </div>
      {/if}
    {/each}
  </div>
  <p class="sr-only" aria-live="polite">{playing ? '' : summary}</p>
  {#if mounted}
    <div class="controls mx-auto flex max-w-sm items-start gap-4 px-2">
      <div class="flex min-w-0 flex-1 flex-col">
        <Slider
          type="single"
          value={position}
          onpointerdown={stop}
          onValueChange={scrub}
          min={0}
          max={200}
          step={1}
          thumbLabel="VM animation"
          thumbText={progressText}
          class="h-8"
        />
        <div class="grid grid-cols-3 font-mono text-xs text-muted-foreground">
          {#each ['Host only', '1 VM', '2 VMs'] as name, i}
            <button
              class="cursor-pointer py-1 first:text-left last:text-right hover:text-foreground aria-pressed:text-signal"
              aria-pressed={position === i * 100}
              onclick={() => animate(position, i * 100)}
            >
              {name}
            </button>
          {/each}
        </div>
      </div>
      <Button
        variant="outline"
        size="icon"
        class="motion-reduce:hidden"
        aria-label={playing
          ? 'Pause VM animation'
          : position === 200
            ? 'Replay VM animation'
            : 'Play VM animation'}
        onclick={() => (playing ? stop() : animate(position === 200 ? 0 : position, 200))}
      >
        {#if playing}<Pause />{:else if position === 200}<RotateCcw />{:else}<Play />{/if}
      </Button>
    </div>
  {:else}
    <div class="h-14"></div>
  {/if}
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
    stroke-dasharray: 1;
    stroke-dashoffset: var(--offset);
    stroke-width: 2;
  }
  .led {
    fill: var(--signal);
  }
  .traces {
    stroke: var(--edge);
    opacity: 0.54;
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
  @media (max-width: 560px) {
    .captions {
      font-size: 22px;
    }
  }
</style>
