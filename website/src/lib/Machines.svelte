<script module lang="ts">
  import { siApple } from 'simple-icons'
  export { mini, definitions }
</script>

<!-- All three machines share a rounded square enclosure, front I/O and recessed base.
     The guests expose the mesh and hidden edges. The host gets solid surfaces. -->
{#snippet mini(wire: boolean, active = true, prefix = '')}
  <g class:wire class:inactive={!active}>
    {#if wire}
      <use href={'#' + prefix + 'mini-foot'} class="hidden-edge" />
      <use href={'#' + prefix + 'mini-lid'} y="66" class="hidden-edge" />
      <path d="M0 -69.8V-3.8M-128 -14V52M128 -14V52" class="hidden-edge" />
      <use
        href={'#' + prefix + 'mini-sides'}
        fill="var(--background)"
        fill-opacity=".28"
        stroke="var(--bright)"
        stroke-width="1.7"
      />
      <g class="mesh">
        {#each [16.5, 33, 49.5] as h}
          <use href={'#' + prefix + 'mini-front'} y={h} />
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
        href={'#' + prefix + 'mini-lid'}
        fill="var(--background)"
        fill-opacity=".64"
        stroke="var(--bright)"
        stroke-width="1.8"
      />
      <use href={'#' + prefix + 'mini-lid'} fill={'url(#' + prefix + 'wire-grid)'} />
      <g transform="matrix(1 .5 -1 .5 0 0)">
        <rect
          x="-32"
          y="-32"
          width="64"
          height="64"
          fill="var(--foreground)"
          mask={'url(#' + prefix + 'guest-logo)'}
        />
      </g>
    {:else}
      <ellipse cx="0" cy="77" rx="113" ry="58" fill={'url(#' + prefix + 'ground)'} />
      <use
        href={'#' + prefix + 'mini-foot'}
        fill={'url(#' + prefix + 'foot)'}
        stroke="#181818"
        stroke-width=".8"
      />
      <use
        href={'#' + prefix + 'mini-sides'}
        fill={'url(#' + prefix + 'alloy)'}
        stroke="var(--rim)"
        stroke-width=".9"
      />
      <use href={'#' + prefix + 'mini-sides'} fill={'url(#' + prefix + 'bevel)'} />
      <use
        href={'#' + prefix + 'mini-front'}
        y="65"
        stroke="white"
        stroke-opacity=".55"
        stroke-width=".8"
      />
      <use
        href={'#' + prefix + 'mini-lid'}
        fill={'url(#' + prefix + 'silver)'}
        stroke="var(--rim)"
        stroke-width="1.2"
      />
      <use
        href={'#' + prefix + 'mini-front'}
        stroke="white"
        stroke-width="1.6"
        stroke-opacity=".85"
      />
      <g transform="matrix(1 .5 -1 .5 0 0)">
        <path
          id={prefix + 'host-logo'}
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

{#snippet definitions(ghost: string, prefix = '')}
  <!-- The projected top and front share the same tangent points. -->
  <path
    id={prefix + 'mini-lid'}
    d="M-139.6 0A39.6 19.8 0 0 1 -128 -14L-28 -64A39.6 19.8 0 0 1 28 -64L128 -14A39.6 19.8 0 0 1 128 14L28 64A39.6 19.8 0 0 1 -28 64L-128 14A39.6 19.8 0 0 1 -139.6 0Z"
  />
  <path
    id={prefix + 'mini-front'}
    d="M-139.6 0A39.6 19.8 0 0 0 -128 14L-28 64A39.6 19.8 0 0 0 28 64L128 14A39.6 19.8 0 0 0 139.6 0"
  />
  <path
    id={prefix + 'mini-sides'}
    d="M-139.6 0V66A39.6 19.8 0 0 0 -128 80L-28 130A39.6 19.8 0 0 0 28 130L128 80A39.6 19.8 0 0 0 139.6 66V0A39.6 19.8 0 0 1 128 14L28 64A39.6 19.8 0 0 1 -28 64L-128 14A39.6 19.8 0 0 1 -139.6 0Z"
  />
  <path
    id={prefix + 'mini-foot'}
    d="M-103 65Q-102 76 -97 82 A97 48.5 0 0 0 97 82Q102 76 103 65A103 51.5 0 0 1 -103 65Z"
  />
  <pattern id={prefix + 'wire-grid'} width="40" height="20" patternUnits="userSpaceOnUse">
    <path d="M0 0 40 20M40 0 0 20" class="mesh" />
  </pattern>
  <linearGradient id={prefix + 'silver'} x1="0" y1="0" x2=".87" y2="1">
    <stop stop-color="#fff" /><stop offset=".46" stop-color="#ebebeb" /><stop
      offset="1"
      stop-color="#c6c6c6"
    />
  </linearGradient>
  <linearGradient id={prefix + 'alloy'}>
    <stop stop-color="#979797" /><stop offset=".035" stop-color="#cecece" />
    <stop offset=".24" stop-color="#c1c1c1" /><stop offset=".407" stop-color="#b8b8b8" />
    <stop offset=".46" stop-color="#c4c4c4" /><stop offset=".49" stop-color="#bcbcbc" />
    <stop offset=".55" stop-color="#939393" /><stop offset=".6" stop-color="#878787" />
    <stop offset=".94" stop-color="#989898" /><stop offset="1" stop-color="#777" />
  </linearGradient>
  <linearGradient id={prefix + 'bevel'} x1="0" y1="0" x2="0" y2="1">
    <stop stop-color="#fff" stop-opacity=".15" /><stop
      offset=".6"
      stop-color="#fff"
      stop-opacity="0"
    /><stop offset="1" stop-color="#000" stop-opacity=".13" />
  </linearGradient>
  <linearGradient id={prefix + 'foot'}>
    <stop stop-color="#151515" /><stop offset=".28" stop-color="#343434" /><stop
      offset=".7"
      stop-color="#101010"
    /><stop offset="1" stop-color="#303030" />
  </linearGradient>
  <radialGradient id={prefix + 'ground'}>
    <stop stop-opacity=".55" /><stop offset="1" stop-opacity="0" />
  </radialGradient>
  <mask
    id={prefix + 'guest-logo'}
    maskUnits="userSpaceOnUse"
    x="-32"
    y="-32"
    width="64"
    height="64"
    style="mask-type:alpha"
  >
    <image x="-32" y="-32" width="64" height="64" href={ghost} class="chip" />
  </mask>
{/snippet}
