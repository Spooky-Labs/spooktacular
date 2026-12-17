<script lang="ts">
  import { ArrowRight, Check, Pause, Play, RotateCcw, StepForward, Terminal } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'

  import { features } from './links'
  import { versions, testCommand, testOutput } from './scenario'

  // This walkthrough is independent of the editable terminal on Features.
  const columns = ['NAME', 'OS', 'STATE', 'CPUS', 'MEMORY', 'RESERVED IP']
  const guests = [
    ['build', 'macos', 'running', '4', '8G', '192.168.64.10'],
    ['dev', 'macos', 'running', '4', '8G', '192.168.65.10'],
  ]
  const commands = [
    { command: 'spook ps', output: null },
    { command: 'spook exec dev -- sw_vers -productVersion', output: versions.dev },
    { command: 'spook exec build -- sw_vers -productVersion', output: versions.build },
    { command: testCommand('build'), output: testOutput },
  ]
  const messages = [
    'Listing active guests…',
    'Both guests are running.',
    'Checking the macOS version on dev…',
    'dev runs macOS 27.1. This job needs 27.0.',
    'Checking the macOS version on build…',
    'build matches the job’s macOS version.',
    'Running the Swift tests on build…',
    '24 tests passed on build with macOS 27.0.',
  ]

  // Even frames reveal a command, odd frames reveal its output. Render the full
  // transcript by default, including in the static page before hydration.
  const last = messages.length - 1
  let frame = $state(last)
  let mode = $state<'complete' | 'playing' | 'paused' | 'manual'>('complete')
  let primary = $state<HTMLElement | null>(null)
  let finish = $state<HTMLElement | null>(null)
  const step = $derived(Math.floor(frame / 2) + 1)

  function advance(next: number) {
    frame = next
    if (frame === last) {
      mode = 'complete'
      if (document.activeElement === finish) primary?.focus({ preventScroll: true })
    }
  }

  function toggle() {
    if (mode === 'complete') {
      const manual = window.matchMedia('(prefers-reduced-motion: reduce)').matches
      mode = manual ? 'manual' : 'playing'
      frame = manual ? 1 : 0
    } else if (mode === 'manual') {
      advance(frame + 2)
    } else {
      mode = mode === 'playing' ? 'paused' : 'playing'
    }
  }

  $effect(() => {
    if (mode !== 'playing') return
    const next = frame + 1
    const timer = window.setTimeout(() => advance(next), 1000)
    return () => window.clearTimeout(timer)
  })
</script>

<section
  id="walkthrough"
  class="shell section-pad grid items-start gap-8 lg:grid-cols-[2fr_3fr] lg:gap-16"
  aria-labelledby="walkthrough-title"
>
  <div class="min-w-0">
    <h2 id="walkthrough-title" class="section-title">Run the tests on the same macOS as CI.</h2>
    <p class="section-lead mt-4 max-w-md">
      CI runs macOS 27.0. Find the guest that matches and run the Swift tests there. Both guests
      have the sample project and Swift installed.
    </p>
    <div class="mt-6 flex flex-wrap items-center gap-3">
      <Button
        bind:ref={primary}
        size="lg"
        class="min-h-11 min-w-28"
        onclick={toggle}
        aria-controls="walkthrough-terminal"
      >
        {#if mode === 'complete'}
          <RotateCcw data-icon="inline-start" aria-hidden="true" /> Replay
        {:else if mode === 'playing'}
          <Pause data-icon="inline-start" aria-hidden="true" /> Pause
        {:else if mode === 'paused'}
          <Play data-icon="inline-start" aria-hidden="true" /> Resume
        {:else}
          <StepForward data-icon="inline-start" aria-hidden="true" /> Next step
        {/if}
      </Button>
      {#if mode === 'complete'}
        <a class="sub-link px-2" href={features + '#demo'}>
          Try these commands <ArrowRight aria-hidden="true" />
        </a>
      {:else}
        <Button
          bind:ref={finish}
          size="lg"
          class="min-h-11"
          variant="ghost"
          onclick={() => advance(last)}
          aria-controls="walkthrough-terminal"
        >
          Finish
        </Button>
      {/if}
    </div>
  </div>

  <figure
    id="walkthrough-terminal"
    class="dark min-w-0 overflow-hidden rounded-xl border bg-background text-foreground"
    data-state={mode}
  >
    <figcaption class="flex items-center gap-2 border-b bg-card px-4 py-3 text-xs">
      <Terminal class="size-4 text-muted-foreground" aria-hidden="true" />
      <span class="font-medium">Simulated terminal</span>
      <span class="ml-auto text-muted-foreground tabular-nums">
        Step {step} of {commands.length}
      </span>
    </figcaption>

    <!-- Keep each line's place during replay so the controls and result stay still. -->
    <div
      class="transcript grid gap-4 px-4 py-5 font-mono text-xs leading-5 sm:px-6 sm:text-sm sm:leading-6"
    >
      {#each commands as line, i (line.command)}
        <div class="min-w-0" class:invisible={frame < i * 2}>
          <div class="flex items-baseline gap-2">
            <span class="text-signal select-none" aria-hidden="true">$</span>
            <code class="min-w-0 text-[1em] [overflow-wrap:anywhere] select-all">
              {#if line.command.endsWith(' -productVersion')}
                {line.command.replace(' -productVersion', '')}
                <span class="whitespace-nowrap">-productVersion</span>
              {:else}
                {line.command}
              {/if}
            </code>
          </div>
          <div class="mt-1" class:invisible={frame < i * 2 + 1}>
            {#if line.output}
              <span class="text-signal">{line.output}</span>
            {:else}
              <table class="inventory w-full text-left font-mono" aria-label="Running guests">
                <thead class="text-muted-foreground">
                  <tr>
                    {#each columns as column}
                      <th scope="col" class="font-normal">{column}</th>
                    {/each}
                  </tr>
                </thead>
                <tbody>
                  {#each guests as row (row[0])}
                    <tr>
                      {#each row as value}
                        <td>
                          {value}
                        </td>
                      {/each}
                    </tr>
                  {/each}
                </tbody>
              </table>
            {/if}
          </div>
        </div>
      {/each}
    </div>
    <div
      role="status"
      aria-atomic="true"
      class="flex min-h-14 items-center gap-2 border-t bg-card px-4 py-3 text-sm"
    >
      {#if mode === 'complete'}
        <Check class="size-4 shrink-0 text-signal" aria-hidden="true" />
      {/if}
      <span>{mode === 'paused' ? 'Paused. ' : ''}{messages[frame]}</span>
    </div>
  </figure>
</section>

<style>
  .transcript {
    container-type: inline-size;
  }
  /* Keep the guest name, state and address visible beside the commands on phones. */
  @container (max-width: 30rem) {
    .inventory :is(th, td):is(:nth-child(2), :nth-child(4), :nth-child(5)) {
      display: none;
    }
    .inventory :is(th, td):last-child {
      text-align: right;
    }
  }
</style>
