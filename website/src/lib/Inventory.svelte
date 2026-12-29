<script lang="ts">
  import { onMount } from 'svelte'
  let ready = $state(false)
  onMount(() => {
    ready = true
  })

  import { Layers, Server, PauseCircle, CircleCheck } from '@lucide/svelte'
  import { mini, definitions } from './Machines.svelte'
  import * as Tabs from '$lib/components/ui/tabs'
  const macs = [
    { name: 'Alder', running: ['build-ios-42', 'test-macos-17'], stopped: [], paused: false },
    { name: 'Cedar', running: ['pi-workspace'], stopped: ['Unassigned VM'], paused: false },
    { name: 'Hemlock', running: [], stopped: [], paused: false },
    { name: 'Spruce', running: ['release-check'], stopped: [], paused: true },
  ]
  let selected = $state('Cedar')
</script>

<div class="overflow-hidden rounded-2xl border bg-background shadow-xl">
  <div class="flex items-center justify-between border-b bg-muted/60 px-5 py-3 text-sm">
    <span class="inline-flex items-center gap-2 font-medium">
      <Server size={15} /> Sample server
    </span>
    <span class="font-mono text-xs text-muted-foreground">
      {macs.length} Macs · {macs.reduce((sum, m) => sum + m.running.length + m.stopped.length, 0)} VMs
    </span>
  </div>
  <Tabs.Root bind:value={selected} class="gap-0">
    <Tabs.List variant="line" class="w-full pt-2 px-3" aria-label="Inspect a sample Mac">
      {#each macs as mac}
        <Tabs.Trigger disabled={!ready} value={mac.name} class="max-sm:px-0.5 max-sm:text-xs">
          {mac.name}
        </Tabs.Trigger>
      {/each}
    </Tabs.List>
    {#each macs as mac}
      {@const prefix = 'sample-' + mac.name + '-'}
      <Tabs.Content value={mac.name} class="p-4 sm:p-5">
        <div class="grid grid-cols-[40%_1fr] items-center gap-4">
          <svg
            class="mini-art w-full [--bright:var(--signal)] [--rim:var(--border)] [--edge:var(--signal)]"
            aria-hidden="true"
            viewBox="-150 -140 300 320"
            fill="none"
            stroke-linejoin="round"
          >
            <defs>{@render definitions(import.meta.env.BASE_URL + 'ghost.png', prefix)}</defs>
            <g transform="translate(0 60) scale(.76)">{@render mini(false, true, prefix)}</g>
            {#each mac.running as vm, i (vm)}
              <g
                class="vm"
                transform={'translate(' +
                  (mac.running.length === 2 ? i * 140 - 70 : 0) +
                  ' -85) scale(.45)'}
              >
                {@render mini(true, true, prefix)}
              </g>
            {/each}
          </svg>
          <div>
            <p class="text-xl font-semibold tracking-tight">{mac.name}</p>
            <p class="mt-1 text-sm flex items-center gap-1.5">
              {#if mac.paused}<PauseCircle size={14} />Scheduling paused{:else}<CircleCheck
                  size={14}
                />Online{/if}
            </p>
            <p class="mt-3 text-xs text-muted-foreground">
              {mac.running.length} running · {mac.paused
                ? '1 slot held'
                : 2 - mac.running.length + ' free'}
            </p>
          </div>
        </div>
        <ul class="min-h-22 text-sm mt-2">
          {#if !mac.running.length && !mac.stopped.length}<li
              class="py-3 text-muted-foreground border-t"
            >
              No VMs on this Mac
            </li>{/if}
          {#each [...mac.running, ...mac.stopped] as vm}
            <li class="flex items-center gap-2 py-2.5 border-t">
              <Layers size={15} />{vm}<span class="ml-auto text-muted-foreground">
                {mac.running.includes(vm) ? 'Running' : 'Stopped'}
              </span>
            </li>
          {/each}
        </ul>
      </Tabs.Content>
    {/each}
  </Tabs.Root>
</div>

<style>
  @media (prefers-reduced-motion: no-preference) {
    .vm {
      animation: boot 0.4s ease-out both;
    }
    @keyframes boot {
      from {
        translate: 0 100px;
        opacity: 0;
      }
    }
  }
</style>
