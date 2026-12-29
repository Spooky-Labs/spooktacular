<script lang="ts">
  import { mini, definitions } from './Machines.svelte'
  let {
    name,
    ghost = import.meta.env.BASE_URL + 'ghost.png',
    label,
    files = 'both',
    restoreFirst = false,
    class: classes = '',
  }: {
    name: string
    ghost?: string
    label?: string
    files?: string
    restoreFirst?: boolean
    class?: string
  } = $props()
  const prefix = $derived(name + '-')
</script>

{#snippet unit(x: number, y: number, scale: number, kind: string, wire = true)}
  <g transform={'translate(' + x + ' ' + y + ') scale(' + scale + ')'}>
    <g class={kind}>{@render mini(wire, true, prefix)}</g>
  </g>
{/snippet}

{#snippet link(path: string)}
  <path d={path} stroke="var(--edge)" stroke-opacity=".4" />
  <path d={path} class="line" pathLength="1" stroke="var(--signal)" stroke-width="1.6" />
{/snippet}

{#snippet disk(x: number, title: string)}
  <g transform={'translate(' + x + ' 152)'}>
    <g class="volume" stroke="var(--bright)" fill="var(--background)" stroke-width="1.4">
      <path d="M-34 0v22a34 11 0 0 0 68 0V0" />
      <path d="M-34 11a34 11 0 0 0 68 0" fill="none" />
      <ellipse rx="34" ry="11" />
      <circle cx="16" cy="25" r="2" fill="var(--signal)" stroke="none" />
      <text y="55">{title}</text>
    </g>
  </g>
{/snippet}

<svg
  class={'scene mini-art ' + classes}
  data-scene={name}
  role={label ? 'img' : undefined}
  aria-label={label}
  aria-hidden={!label}
  viewBox="0 0 440 232"
  width="440"
  height="232"
  fill="none"
  stroke-linejoin="round"
>
  <defs>
    {@render definitions(ghost, prefix)}
    <pattern id={prefix + 'grid'} width="40" height="20" patternUnits="userSpaceOnUse">
      <path
        d="M0 0 40 20M0 20 40 0"
        stroke="currentColor"
        stroke-opacity=".09"
        stroke-width=".65"
      />
      <path d="M17 10h6m-3 -3v6" stroke="currentColor" stroke-opacity=".21" />
    </pattern>
    <radialGradient id={prefix + 'fade'}>
      <stop offset="45%" stop-color="white" /><stop
        offset="100%"
        stop-color="white"
        stop-opacity="0"
      />
    </radialGradient>
    <mask id={prefix + 'mask'}>
      <ellipse cx="220" cy="118" rx="227" ry="123" fill={'url(#' + prefix + 'fade)'} />
    </mask>
  </defs>
  <rect
    width="440"
    height="232"
    fill={'url(#' + prefix + 'grid)'}
    mask={'url(#' + prefix + 'mask)'}
  />
  {#if name === 'host'}
    {@render link('M220 170L105 112V108M220 170L335 112V108')}
    {@render unit(220, 143, 0.62, 'base', false)}
    {@render unit(105, 48, 0.52, 'divide left')}
    {@render unit(335, 48, 0.52, 'divide right')}
  {:else if name === 'stage'}
    {#key files}
      <g stroke="var(--bright)" stroke-width="1.6" stroke-linecap="round">
        <g transform="translate(65 47)" opacity={files === 'key' ? 0.35 : 1}>
          <path d="M-18-23H5l13 13v33h-36ZM5-23v13h13" fill="var(--background)" />
          <path d="m-10-4 6 6-6 6M0 9h10" stroke="var(--signal)" stroke-width="2.5" />
          <text y="46">setup.sh</text>
        </g>
        <g transform="translate(65 153)" opacity={files === 'script' ? 0.35 : 1}>
          <path d="M-4 5a14 14 0 1 1 0-10H22l6 5-7 7-5-5-5 5-5-5-3 3Z" fill="var(--background)" />
          <circle cx="-19" cy="0" r="3.5" fill="var(--signal)" stroke="none" />
          <text y="39">Public key</text>
        </g>
        {#each ['M96 48h36l47 23v58l34 17', 'M108 152h38l38 19h31'] as path, i}
          <path d={path} stroke="var(--edge)" stroke-dasharray="2 5" />
          {#if files === 'both' || files === (i ? 'key' : 'script')}
            <path
              d={path}
              class="deposit"
              pathLength="1"
              stroke="var(--signal)"
              stroke-width="3"
              style:animation-delay={i * 0.45 + 's'}
            />
          {/if}
        {/each}
      </g>
      <g transform="translate(309 153) scale(.73)">
        {#each [16, 0] as offset}
          <g transform={'translate(0 ' + offset + ')'}>
            <use
              href={'#' + prefix + 'mini-lid'}
              stroke="var(--signal)"
              stroke-width="2"
              fill="var(--background)"
            />
            <use href={'#' + prefix + 'mini-lid'} fill={'url(#' + prefix + 'wire-grid)'} />
          </g>
        {/each}
      </g>
      {@render unit(309, 64, 0.73, 'staged-guest')}
      <text x="309" y="189" class="arrive">Data</text>
    {/key}
  {:else if name === 'registry'}
    {@render link('M76 131V98L173 53')}
    {@render link('M268 53L364 98V131')}
    <g transform="translate(220 31)">
      {#each [30, 15, 0] as y}
        <g transform={'translate(0 ' + y + ') scale(.34)'}>
          <use
            href={'#' + prefix + 'mini-lid'}
            fill="var(--background)"
            stroke="var(--bright)"
            stroke-width="4"
          />
          <use href={'#' + prefix + 'mini-lid'} fill={'url(#' + prefix + 'wire-grid)'} />
        </g>
      {/each}
    </g>
    <text x="220" y="115">Registry</text>
    {@render unit(76, 142, 0.48, 'base', false)}
    {@render unit(364, 142, 0.48, 'arrive', false)}
    <text x="76" y="225">Push</text>
    <text x="364" y="225">Pull</text>
  {:else if name === 'branch'}
    {@render link('M220 81V91L98 151M220 91L342 151')}
    <g transform="translate(220 49) scale(.47)">
      <use
        href={'#' + prefix + 'mini-lid'}
        fill="var(--background)"
        stroke="var(--bright)"
        stroke-width="2"
        stroke-dasharray="6 4"
      />
      <use href={'#' + prefix + 'mini-lid'} fill={'url(#' + prefix + 'wire-grid)'} />
      <rect
        x="-32"
        y="-32"
        width="64"
        height="64"
        transform="matrix(1 .5 -1 .5 0 0)"
        fill="var(--foreground)"
        mask={'url(#' + prefix + 'guest-logo)'}
      />
    </g>
    <text x="344" y="58">template</text><path d="M294 52h-11" stroke="var(--edge)" />
    {@render unit(98, 137, 0.56, 'clone left')}
    {@render unit(342, 137, 0.56, 'clone right')}
    <g class="arrive"><text x="98" y="227">job-01</text><text x="342" y="227">job-02</text></g>
  {:else if name === 'stack'}
    {#each [0, 1, 2] as i}
      <g transform={'translate(220 ' + (162 - i * 26) + ') scale(.76)'}>
        <g class="checkpoint" style:animation-delay={i * 0.19 + 's'}>
          <use href={'#' + prefix + 'mini-lid'} stroke="var(--edge)" fill="var(--background)" />
          <use href={'#' + prefix + 'mini-lid'} fill={'url(#' + prefix + 'wire-grid)'} />
        </g>
      </g>
    {/each}
    {@render unit(220, 64, 0.76, 'revert')}
    <path
      d="M340 163c52-38 52-86 0-112m3 15-3-15 15-3"
      class="back"
      stroke-width="2"
      stroke="var(--signal)"
      pathLength="1"
    />
  {:else if name === 'network'}
    {@render link('M100 156v8l45 22h54l42-21h78l21-11')}
    <path
      class="reply"
      d="M340 162l-21 11h-78l-42 21h-54l-45-22"
      stroke="var(--signal)"
      stroke-opacity=".55"
      pathLength="1"
    />
    <text class="shell" x="220" y="137">Your SSH client</text>
    {@render unit(100, 75, 0.63, 'source', false)}
    {@render unit(340, 75, 0.63, 'remote')}
    <g class="arrive">
      <text x="100" y="220">Host</text><text x="340" y="220">192.168.64.10</text>
    </g>
  {:else if name === 'install'}
    {@render unit(220, 104, 0.72, 'source', false)}
    <g class="package">
      <g
        transform="translate(220 25)"
        fill="var(--background)"
        stroke="var(--bright)"
        stroke-width="1.6"
        stroke-linejoin="round"
      >
        <path d="M-36 0 0-18 36 0V36L0 54-36 36Z" />
        <path d="M-36 0 0 18 36 0M0 18V54M-18-9 18 9V22" />
        <path d="m-26 25 5 7 10-9" stroke="var(--signal)" stroke-width="3" fill="none" />
      </g>
    </g>
    <g class="arrive">
      <circle cx="135" cy="220" r="4" fill="var(--signal)" /><text x="228" y="225">
        spookd online
      </text>
    </g>
  {:else if name === 'preflight'}
    {@render link('M174 125h34l35-18h36')}
    {@render unit(326, 87, 0.68, 'source')}
    <g transform="translate(20 48)">
      <rect width="158" height="137" rx="9" stroke="var(--edge)" fill="var(--background)" />
      <text x="79" y="25">preflight</text>
      <path d="M1 38h156" stroke="var(--edge)" opacity=".55" />
      {#each ['service', 'VM state', 'address'] as title, i}
        <g transform={'translate(20 ' + (60 + i * 29) + ')'}>
          <path
            class="tick"
            style:animation-delay={1.4 + i * 0.8 + 's'}
            d="M0 0l5 5 9-11"
            stroke-width="2.5"
            stroke="var(--signal)"
            pathLength="1"
          />
          <text x="74" y="5">{title}</text>
        </g>
      {/each}
    </g>
    <text x="326" y="210">dev</text>
  {:else if name === 'first'}
    {@render unit(105, 94, 0.65, 'source', false)}
    {@render link('M105 179v10l32 16h157l40-20v-20')}
    {@render unit(334, 79, 0.635, 'first-boot')}
    <text class="arrive" x="223" y="191">spook run dev</text>
  {:else if name === 'benchmark'}
    {@render unit(98, 65, 0.55, 'source', false)}
    {@render unit(342, 65, 0.55, 'remote')}
    <text x="98" y="154">Host</text>
    <text x="342" y="154">Guest</text>
    {#each ['M98 166v8l30 15h24l34-17', 'M342 166v8l-30 15h-24l-34-17'] as route, i}
      <path d={route} stroke="var(--edge)" stroke-opacity=".45" />
      <path
        d={route}
        class="line"
        style:animation-delay={0.45 + i * 1.65 + 's'}
        stroke="var(--signal)"
        stroke-width="2"
        pathLength="1"
      />
    {/each}
    {@render disk(220, 'EBS')}
  {:else if name === 'disks'}
    {#each restoreFirst ? [335, 105] : [105, 335] as x, i}
      <g class:replace={i === 1}>
        {@render link('M' + x + ' 123v20')}
        {#if !i}
          <path
            class="activity"
            d={'M' + x + ' 123v20'}
            pathLength="1"
            stroke="var(--bright)"
            stroke-dasharray=".18 1"
            stroke-width="3"
          />
        {/if}
        {@render unit(x, 48, 0.555, i ? 'target' : 'source')}
        {@render disk(x, x === 105 ? 'SpookA' : 'SpookB')}
      </g>
    {/each}
  {/if}
</svg>
