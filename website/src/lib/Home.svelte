<script lang="ts">
  import Scene from './Scene.svelte'
  import { ArrowRight, ArrowUpRight, SquareTerminal, ChevronRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { Separator } from '$lib/components/ui/separator'
  import Topology from './Topology.svelte'
  import Replay from './Replay.svelte'
  import Install from './Install.svelte'
  import type { Simulation } from './simulation.svelte'
  import { features, downloads, guides, type Release } from './links'
  let { lab, release }: { lab: Simulation; release: Release } = $props()
  const examples = [
    {
      figure: 'branch',
      title: 'Clone a Mac for each build',
      description:
        'Give each build a fresh copy of macOS. Keep the template and discard the VM when the job finishes.',
      url: features + '#clean-builds',
    },
    {
      figure: 'stack',
      title: 'Roll back an Xcode upgrade',
      description:
        'Take a snapshot before installing a new Xcode. Restore the same Mac if your tests break.',
      url: features + '#rollback',
    },
    {
      figure: 'network',
      title: 'Reconnect by name',
      description:
        'Leave a guest running on a remote Mac. Find it by name when you reconnect from another shell.',
      url: features + '#remote',
    },
  ]
</script>

<section class="hero shell">
  <div class="intro">
    <a class="release" href={downloads}>
      <span class="size-1.5 rounded-full bg-signal"></span>{release?.version ??
        'Latest release'}<span class="mx-0.5 h-3 border-l"></span>
      Downloads <ChevronRight class="size-3.5" aria-hidden="true" />
    </a>
    <h1>Run macOS VMs<br />from your shell<span class="text-signal">.</span></h1>
    <p>
      Run CI on one virtual Mac and try the next Xcode on the other. Both VMs keep running when you
      close Terminal or disconnect from an EC2 Mac.
    </p>
    <div class="actions mt-8 flex flex-wrap gap-2.5">
      <Button href="#install" size="lg" class="h-11 gap-2.5 px-5! text-[15px]">
        Get started <ArrowRight data-icon="inline-end" />
      </Button>
      <Button
        href={features + '#demo'}
        size="lg"
        variant="outline"
        class="h-11 gap-2.5 px-5! text-[15px]"
      >
        <SquareTerminal data-icon="inline-start" /> Try the CLI
      </Button>
    </div>
    <div class="requirements">
      Apple Silicon <span>·</span> macOS 27+ <span>·</span> Open source (MIT)
    </div>
  </div>
  <div class="hero-art">
    <Topology {lab} />
  </div>
</section>
<Separator />
<div id="dashboard"><Replay /></div>
<Separator />
<section
  id="features"
  aria-label="Features"
  class="shell grid gap-9 py-12 md:grid-cols-3 md:gap-10 lg:gap-16 lg:py-14"
>
  {#each examples as feature}
    <article>
      <a href={feature.url} class="group block">
        <Scene name={feature.figure} />
        <h2 class="mt-5 flex items-center gap-1.5 text-lg font-semibold tracking-tight">
          {feature.title}<ArrowUpRight
            class="size-4 shrink-0 text-muted-foreground group-hover:text-signal"
            aria-hidden="true"
          />
        </h2>
        <p class="mt-2 text-[15px] leading-relaxed text-muted-foreground">
          {feature.description}
        </p>
      </a>
    </article>
  {/each}
</section>
<Separator />
<section class="shell grid gap-7 py-14 md:grid-cols-2 md:items-center lg:gap-20 lg:py-20">
  <Scene
    name="disks"
    class="mx-auto"
    label="Each guest writes to its own disk, SpookA or SpookB."
  />
  <div>
    <p class="eyebrow">Storage on EC2 Mac</p>
    <h2 class="section-title">Restore one VM while the other keeps building.</h2>
    <p class="section-lead mt-4">
      Mount a separate EBS volume for each guest. Spooktacular keeps the boot disk, snapshots and
      virtual Mac identity together. You can stop one guest for a backup without taking the host
      offline.
    </p>
    <a class="sub-link mt-6" href={guides + 'independentstorage/'}>
      See the disk layout and recovery steps <ArrowRight aria-hidden="true" />
    </a>
  </div>
</section>
<Separator />
<Install {release} />

<style>
  .hero {
    display: grid;
    align-items: center;
    gap: 4%;
    grid-template-columns: 1fr 1.1fr;
    padding-block: clamp(4rem, 7vw, 7rem);
  }
  .intro {
    min-width: 0;
    container-type: inline-size;
  }
  .release {
    display: inline-flex;
    align-items: center;
    gap: 0.6rem;
    color: var(--muted-foreground);
    font-size: 13px;
    font-weight: 500;
  }
  .release:hover {
    color: var(--foreground);
  }
  h1 {
    margin-block: 1.25rem 1.5rem;
    line-height: 1.03;
    font-size: min(13cqi, 5rem);
    font-weight: 620;
    letter-spacing: -0.054em;
  }
  .intro p {
    font-size: clamp(1.05rem, 4cqi, 1.25rem);
    letter-spacing: -0.021em;
    line-height: 1.55;
    max-width: 40ch;
    color: var(--muted-foreground);
    text-wrap: pretty;
  }
  .requirements {
    margin-top: 1.25rem;
    display: flex;
    align-items: center;
    gap: 0.7em;
    font-size: clamp(0.71rem, 2.65cqi, 0.8125rem);
    color: var(--muted-foreground);
  }
  .hero-art {
    container-type: inline-size;
  }
  @media (max-width: 899px) {
    .hero {
      grid-template-columns: 1fr;
      gap: 3.6rem;
      padding-block: 3.25rem 2.25rem;
    }
    .intro,
    .hero-art {
      width: 100%;
      max-width: 35rem;
      margin: auto;
    }
    .hero-art {
      max-width: 34rem;
    }
    h1 {
      font-size: 12.7cqi;
    }
  }
  @media (max-width: 380px) {
    .actions {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 0.45rem;
    }
    .intro .actions :global(a) {
      padding-inline: 0.35rem !important;
      gap: 0.5rem;
      font-size: 0.875rem;
    }
    .hero {
      padding-block: 2.5rem 2rem;
      gap: 3rem;
    }
  }
</style>
