<script lang="ts">
  import Study from './Study.svelte'
  import {
    ArrowRight,
    ArrowDown,
    SquareTerminal,
    Layers3,
    History,
    EthernetPort,
  } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { Separator } from '$lib/components/ui/separator'
  import FAQ from './FAQ.svelte'
  import Console from './Console.svelte'
  import Commands from './Commands.svelte'
  import { guides, downloads } from './links'
  import type { Simulation } from './simulation.svelte'
  let { lab }: { lab: Simulation } = $props()

  const workflows = [
    {
      id: 'clean-builds',
      figure: 'branch',
      icon: Layers3,
      label: 'Clean builds',
      title: 'Start each job from the same template',
      text: 'An old cache or a package installed by another job can change a test result. Start each run from the same macOS template. Each job gets its own writable disk, network address and machine identity.',
      task: 'Create the template once, before first boot',
      lines: ['spook create base', 'spook template create clean --from base'],
      next: 'Start a disposable guest for each job',
      more: [
        'spook create job --from clean --ephemeral --ssh-key ~/.ssh/id_ed25519.pub',
        'spook run job --wait',
      ],
      note: 'Use your own public key. Copy out test results before stopping the guest. Shutdown deletes the job VM and leaves the template ready for the next build.',
      url: 'environments/',
      link: 'Set up the same tools on every guest',
    },
    {
      id: 'rollback',
      figure: 'stack',
      icon: History,
      label: 'Toolchain upgrades',
      title: 'Try a new Xcode against the same tests',
      text: 'Take a snapshot of your development VM before you upgrade. Run the same tests with the new toolchain. If they fail, you can return to yesterday’s setup without reinstalling macOS or changing the host.',
      task: 'Save a checkpoint while dev is stopped',
      lines: ['spook ps -a', 'spook snapshot create dev baseline', 'spook snapshot list dev'],
      note: 'Restore replaces the guest disk. Save any work you want to keep elsewhere first. Separate data volumes are outside the snapshot.',
      url: 'storage/',
      link: 'How to restore the checkpoint',
    },
    {
      id: 'remote',
      figure: 'network',
      icon: EthernetPort,
      label: 'Remote access',
      title: 'Pick up a build from another shell',
      text: 'The Mac runs your VM as a background service. Reconnect to the host, find the guest by name and check it from a new shell. Its reserved IP stays the same.',
      task: 'Reconnect to a guest with SSH configured',
      lines: ['spook ps', 'spook exec build -- hostname', 'spook ssh build'],
      note: 'The VM stays up when you disconnect. Run the build in a CI runner or a persistent session inside the guest so it can outlive the shell too.',
      url: 'guestaccess/',
      link: 'Configure SSH for a remote Mac',
    },
  ]
</script>

<section class="shell section-pad grid gap-10 lg:grid-cols-[1.6fr_1fr] lg:items-center lg:gap-20">
  <div>
    <p class="eyebrow">Features</p>
    <h1 class="page-heading">
      Give CI a clean Mac<span class="text-signal">.</span><br />Keep yours as it is<span
        class="text-signal"
      >
        .
      </span>
    </h1>
    <p class="section-lead mt-5 max-w-xl">
      Run a disposable build machine alongside your development VM on one Apple Silicon Mac. Manage
      both from the terminal, even when the Mac is in a rack.
    </p>
    <div class="mt-7 flex flex-wrap gap-3">
      <Button size="lg" href="#demo" class="h-11 px-5!">
        <SquareTerminal data-icon="inline-start" />Try the CLI
      </Button>
      <Button size="lg" variant="outline" href={downloads} class="h-11 px-5!">
        Downloads <ArrowRight data-icon="inline-end" />
      </Button>
    </div>
  </div>
  <nav class="divide-y border-y" aria-label="Feature guides">
    {#each workflows as workflow}
      <a
        class="group flex items-center gap-4 py-5 font-medium hover:text-signal"
        href={'#' + workflow.id}
      >
        <workflow.icon size={20} class="text-signal" aria-hidden="true" />{workflow.label}
        <ArrowDown
          class="ml-auto size-4 text-muted-foreground transition-transform group-hover:translate-y-0.5"
          aria-hidden="true"
        />
      </a>
    {/each}
  </nav>
</section>
<Separator />
<Console {lab} />
{#each workflows as workflow}
  <Separator />
  <section
    id={workflow.id}
    aria-labelledby={workflow.id + '-title'}
    class="shell grid items-start gap-7 py-14 lg:grid-cols-[2fr_3fr] lg:gap-16 lg:py-20"
  >
    <div>
      <div class="mb-6 max-w-sm"><Study name={workflow.figure} title={workflow.label} /></div>
      <p class="eyebrow">{workflow.label}</p>
      <h2 class="section-title" id={workflow.id + '-title'}>{workflow.title}</h2>
      <p class="section-lead mt-4">{workflow.text}</p>
      <a class="sub-link mt-5" href={guides + workflow.url}>
        {workflow.link}<ArrowRight aria-hidden="true" />
      </a>
    </div>
    <div class="grid min-w-0 gap-3">
      <h3 class="font-semibold tracking-tight">{workflow.task}</h3>
      <Commands lines={workflow.lines} />
      {#if workflow.more}
        <h3 class="mt-3 font-semibold tracking-tight">{workflow.next}</h3>
        <Commands lines={workflow.more} />
      {/if}
      <p class="mt-1 text-sm leading-relaxed text-muted-foreground">{workflow.note}</p>
    </div>
  </section>
{/each}
<Separator />
<FAQ />
