<script lang="ts">
  import { onMount } from 'svelte'
  let ready = $state(false)
  onMount(() => {
    ready = true
  })

  import { mini, definitions } from './Machines.svelte'
  import * as Tabs from '$lib/components/ui/tabs'

  // A has one guest, B is empty and C has paused scheduling.
  const plans = [
    {
      count: '1',
      added: [1, 0, 0],
      result: 'Alder takes the VM. It already has one guest and enough room for another.',
    },
    {
      count: '2',
      added: [1, 1, 0],
      result: 'Alder fills its last slot. The second VM starts on Birch.',
    },
    {
      count: '3',
      added: [1, 2, 0],
      result: 'One VM fits on Alder and two on Birch. Cedar stays paused.',
    },
    {
      count: '4',
      added: [0, 0, 0],
      result: 'Only three slots are free. The server would refuse the entire group.',
    },
  ]
  let count = $state('3')
</script>

<div class="placement">
  <Tabs.Root bind:value={count}>
    <div class="flex flex-wrap gap-2 items-center justify-between">
      <span class="font-mono text-sm">macOS VMs</span>
      <Tabs.List aria-label="Requested macOS VMs">
        {#each plans as plan}
          <Tabs.Trigger disabled={!ready} value={plan.count} class="min-w-8">
            {plan.count}
          </Tabs.Trigger>
        {/each}
      </Tabs.List>
    </div>
    {#each plans as plan}
      {@const prefix = 'placement-' + plan.count + '-'}
      <Tabs.Content value={plan.count}>
        <svg
          viewBox="0 0 540 250"
          class="mini-art w-full [--bright:var(--signal)] [--rim:var(--border)] [--edge:var(--signal)]"
          fill="none"
          stroke-linejoin="round"
          aria-hidden="true"
        >
          <defs>{@render definitions(import.meta.env.BASE_URL + 'ghost.png', prefix)}</defs>
          {#each plan.added as added, i}
            <g transform={'translate(' + (90 + i * 180) + ' 0)'}>
              <g transform="translate(0 126) scale(.49)">{@render mini(false, i !== 2, prefix)}</g>
              {#each [-41, 41] as x, j}
                {@const existing = i === 0 && j === 0}
                {@const occupied = existing || j < added + (i === 0 ? 1 : 0)}
                <g transform={'translate(' + x + ' 40)'}>
                  {#if occupied}
                    <path
                      d={'M0 37v10L' + -x * 0.5 + ' 72'}
                      stroke={existing ? 'currentColor' : 'var(--signal)'}
                      stroke-width="1.5"
                      stroke-dasharray="4 4"
                    />
                    <g class:arriving={!existing} class:existing transform="scale(.24)">
                      {@render mini(true, true, prefix)}
                    </g>
                  {:else}
                    <path
                      d="M-30 8L0 -7 30 8 0 23Z"
                      stroke="currentColor"
                      opacity=".35"
                      stroke-dasharray="3 4"
                    />
                  {/if}
                </g>
              {/each}
              <text
                y="218"
                fill="currentColor"
                font-size="22"
                font-weight="550"
                text-anchor="middle"
              >
                {['Alder', 'Birch', 'Cedar'][i]}
              </text>
              <text y="244" fill="var(--muted-foreground)" font-size="19" text-anchor="middle">
                {i === 2
                  ? 'Paused'
                  : added
                    ? '+' + added + ' new'
                    : i === 0
                      ? '1 running'
                      : 'Empty'}
              </text>
            </g>
          {/each}
        </svg>
        <p class="mt-4 min-h-16 text-sm leading-relaxed" aria-live="polite">{plan.result}</p>
      </Tabs.Content>
    {/each}
  </Tabs.Root>
</div>

<style>
  .placement {
    padding: clamp(0.9rem, 2vw, 1.7rem);
    border-block: 1px solid var(--border);
    background: linear-gradient(180deg, transparent, var(--muted) 175%);
  }
  .existing {
    filter: grayscale(1);
  }
  @media (prefers-reduced-motion: no-preference) {
    .arriving {
      animation: lift 0.55s cubic-bezier(0.22, 0.68, 0.2, 1) both;
    }
    @keyframes lift {
      from {
        translate: 0 66px;
        opacity: 0;
      }
      to {
        translate: 0 0;
        opacity: 1;
      }
    }
  }
</style>
