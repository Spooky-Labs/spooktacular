<script lang="ts">
  import * as Tabs from '$lib/components/ui/tabs'
  import Study from './Study.svelte'
  import Commands from './Commands.svelte'
  import Scene from './Scene.svelte'
  import { ArrowRight, ArrowUpRight, Layers3, ChevronRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { Separator } from '$lib/components/ui/separator'
  import Topology from './Topology.svelte'
  import Install from './Install.svelte'
  import { features, downloads, guides, server, desktop, type Release } from './links'
  let { release }: { release: Release } = $props()
  const choices = [
    {
      id: 'script',
      label: 'Script',
      flags: '--user-data ./setup.sh --no-remote-login',
      detail: 'The guest runs your trusted Bash script once as root. Remote Login stays off.',
    },
    {
      id: 'key',
      label: 'Public key',
      flags: '--ssh-key ~/.ssh/id_ed25519.pub --offline-keys',
      detail:
        'Install a public key on disk. Keep the private key on the host and verify the guest fingerprint on first login.',
    },
    {
      id: 'both',
      label: 'Both',
      flags: '--user-data ./setup.sh --ssh-key ~/.ssh/id_ed25519.pub --offline-keys',
      detail:
        'Run the script once as guest root and keep the public key for later SSH sessions. Verify the guest fingerprint on first login.',
    },
  ]
  let selected = $state('script')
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
    <h1>Run two macOS VMs<br />on one Mac<span class="text-signal">.</span></h1>
    <p>
      Keep one virtual machine for development and use a fresh one for each build. Manage both from
      the terminal on your Mac or an EC2 Mac instance.
    </p>
    <div class="actions mt-8 flex flex-wrap gap-2.5">
      <Button href="#install" size="lg" class="h-11 gap-2.5 text-[15px]">
        Install Spooktacular <ArrowRight data-icon="inline-end" />
      </Button>
      <Button href={features} size="lg" variant="outline" class="h-11 gap-2.5 text-[15px]">
        <Layers3 data-icon="inline-start" /> Features
      </Button>
    </div>
    <div class="requirements">
      Apple Silicon <span>·</span> macOS 27+ <span>·</span> Open source (MIT)
    </div>
  </div>
  <div class="hero-art" id="dashboard">
    <Topology />
  </div>
</section>
<Separator />
<section
  id="first-boot"
  class="shell grid items-center gap-8 py-14 md:grid-cols-2 lg:gap-20 lg:py-20"
>
  <div class="min-w-0">
    <p class="eyebrow">First boot</p>
    <h2 class="section-title">What goes on the guest disk?</h2>
    <p class="section-lead mt-4">
      Choose what to install before boot. Authorize the write on the host, then set a separate guest
      password at startup.
    </p>
    <Tabs.Root bind:value={selected} class="mt-5 gap-4">
      <Tabs.List variant="line" aria-label="First-boot files" class="border-b">
        {#each choices as choice}
          <Tabs.Trigger value={choice.id} class="px-3">{choice.label}</Tabs.Trigger>
        {/each}
      </Tabs.List>
      {#each choices as choice}
        <Tabs.Content value={choice.id} class="min-w-0">
          <Commands lines={['spook create build ' + choice.flags, 'spook run build']} />
          <p class="mt-4 text-sm leading-relaxed text-muted-foreground">{choice.detail}</p>
        </Tabs.Content>
      {/each}
    </Tabs.Root>
    <a class="sub-link mt-6" href={features + '#first-boot'}>
      Check the script result and SSH access <ArrowRight aria-hidden="true" />
    </a>
  </div>
  <Study name="stage" files={selected} title="First-boot files on the guest Data volume" />
</section>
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
    <h2 class="section-title">Choose where your VM disks live.</h2>
    <p class="section-lead mt-4">
      Start with the root EBS volume. If you need a separate backup for each guest, check that the
      background service can read and write each additional volume before you move a VM.
    </p>
    <a class="sub-link mt-6" href={guides + 'aws/'}>
      Compare EBS layouts and access checks <ArrowRight aria-hidden="true" />
    </a>
  </div>
</section>
<Separator />
<section class="shell section-pad grid gap-8 lg:grid-cols-2 lg:gap-20">
  <div>
    <p class="eyebrow">Multiple Macs</p>
    <h2 class="section-title">Use the same build image on every Mac.</h2>
    <p class="section-lead mt-4">
      Publish a clean macOS or ARM64 Linux template to your private OCI registry. Pin its digest so
      every clone starts from the same disk image and gets its own VM identity.
    </p>
    <a class="sub-link mt-5" href={guides + 'registry/'}>
      Share a template with the CLI <ArrowRight />
    </a>
  </div>
  <div>
    <p class="eyebrow">Server and Desktop</p>
    <h2 class="section-title">Choose where the next VM runs.</h2>
    <p class="section-lead mt-4">
      Connect your Macs to Server. In Desktop, select the hosts you want to use, preview a launch
      and follow each guest as it starts.
    </p>
    <div class="flex gap-5 flex-wrap mt-5">
      <a class="sub-link" href={server}>Explore Server <ArrowRight /></a>
      <a class="sub-link" href={desktop}>Explore Desktop <ArrowRight /></a>
    </div>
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
    font-size: min(10.4cqi, 5rem);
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
  .actions :global(a) {
    padding-inline: 1.25rem;
    transition-property: color, background-color, border-color;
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
  }
  @media (max-width: 420px) {
    .actions {
      display: grid;
      grid-template-columns: 1.55fr 1fr;
      gap: 0.45rem;
    }
    .actions :global(a) {
      padding-inline: 0.35rem;
      gap: 0.5rem;
      font-size: 0.875rem;
    }
  }
  @media (max-width: 380px) {
    .hero {
      padding-block: 2.5rem 2rem;
      gap: 3rem;
    }
  }
  @media (max-width: 350px) {
    .actions :global(svg) {
      display: none;
    }
  }
</style>
