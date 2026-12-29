<script lang="ts">
  import { ArrowRight, ArrowUpRight, Package, SquareTerminal, ShieldCheck } from '@lucide/svelte'
  import { repository, installation, guides, server, desktop, type Release } from './links'
  import DownloadButton from './DownloadButton.svelte'
  import Commands from './Commands.svelte'
  import { brew, configure } from './setup'
  let { release }: { release: Release } = $props()
</script>

<div class="shell max-w-4xl py-12 sm:py-16 lg:py-20">
  <header class="mb-9 sm:mb-12">
    <div class="mb-5 flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
      {#if release}
        <span class="inline-flex items-center gap-2 font-mono text-signal">
          <span class="size-1.5 rounded-full bg-signal"></span>{release.version}
        </span>
        {#if release.published}
          <time class="text-muted-foreground" datetime={release.published}>
            {new Date(release.published).toLocaleDateString('en-US', {
              year: 'numeric',
              month: 'long',
              day: 'numeric',
              timeZone: 'UTC',
            })}
          </time>
        {/if}
      {/if}
      <a class="sub-link" href={release?.notes ?? repository + '/releases/latest'}>
        Release notes <ArrowUpRight aria-hidden="true" />
      </a>
    </div>
    <h1 class="page-heading">Download Spooktacular<span class="text-signal">.</span></h1>
    <p class="section-lead mt-4">
      For Apple Silicon Macs running macOS 27 or later. Installation requires administrator access.
    </p>
  </header>

  <section aria-labelledby="brew-heading" class="rounded-xl border bg-card p-5 sm:p-8">
    <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
      <SquareTerminal class="size-6 text-signal" aria-hidden="true" />
      <h2 id="brew-heading" class="text-xl font-semibold tracking-tight sm:text-2xl">Homebrew</h2>
      <span class="text-sm font-medium text-signal">Recommended</span>
    </div>
    <p class="mt-3 mb-5 leading-relaxed text-muted-foreground">
      Run this as the Mac user who will manage the VMs. If Terminal asks for a password, enter your
      Mac login password to install the system service. No signup required.
    </p>
    <Commands lines={[brew]} />
    <div class="mt-5 flex flex-wrap items-center justify-between gap-3 text-sm">
      <a class="sub-link" href="https://brew.sh/">
        Get Homebrew <ArrowUpRight aria-hidden="true" />
      </a>
      <a class="sub-link" href="#upgrade">Upgrading? <ArrowRight aria-hidden="true" /></a>
    </div>
  </section>

  <section aria-labelledby="package-heading" class="py-9 sm:py-11">
    <div class="flex flex-wrap items-center justify-between gap-5">
      <div class="min-w-0">
        <h2
          id="package-heading"
          class="flex items-center gap-3 text-xl font-semibold tracking-tight sm:text-2xl"
        >
          <Package class="size-6 text-signal" aria-hidden="true" />macOS installer
        </h2>
        <p class="mt-2 text-sm text-muted-foreground">Apple Silicon · Signed and notarized</p>
      </div>
      <DownloadButton {release} />
    </div>
    <p class="mt-5 leading-relaxed text-muted-foreground">
      The first time you install the package directly, run one command to let your existing Mac user
      manage VMs. Upgrades keep this setting.
    </p>
    <div class="mt-4 flex flex-wrap items-center gap-x-6 gap-y-3">
      {#if release}
        <a href={release.checksum} class="sub-link">
          <ShieldCheck aria-hidden="true" /> Download checksum (SHA-256)
        </a>
      {/if}
      <a class="sub-link" href={repository + '/releases'}>
        All releases <ArrowUpRight aria-hidden="true" />
      </a>
    </div>
    <details class="mt-5 border-y">
      <summary class="cursor-pointer py-4 text-sm font-medium hover:underline">
        Verify and install the package
      </summary>
      <div class="grid gap-4 pb-5 text-sm leading-relaxed">
        {#if release}
          <p>
            Save <code class="[overflow-wrap:anywhere]">{release.name}</code> and the matching checksum
            in the same folder. In Terminal, run these checks from that folder.
          </p>
          <Commands
            lines={[
              'shasum -a 256 -c ' + release.name + '.sha256',
              'pkgutil --check-signature ' + release.name,
            ]}
          />
          {#if release.digest}
            <p class="flex flex-wrap items-baseline gap-x-4 gap-y-1 text-muted-foreground">
              SHA-256 <code class="select-all break-all text-foreground">{release.digest}</code>
            </p>
          {/if}
          <p>
            Only open the package if the checksum reports <code>OK</code> and the signature is
            trusted with Developer ID Installer team ID <code>4AM5US9G8B</code>.
            <a
              href={repository + '/blob/main/SECURITY.md#verify-a-download'}
              class="underline underline-offset-4"
            >
              Verify build provenance
            </a>
          </p>
        {:else}
          <p>
            Get the package and matching checksum from GitHub Releases. Follow the
            <a href={installation + '#download'} class="underline underline-offset-4">
              verification guide
            </a> before opening the installer.
          </p>
        {/if}
        <p>
          Open the package and follow the prompts in Installer. On first install only, run this as
          the existing Mac user who will manage the VMs. This starts the local service.
        </p>
        <Commands lines={[configure]} />
      </div>
    </details>
  </section>

  <section aria-labelledby="check-heading" class="grid items-start gap-5 sm:grid-cols-2 sm:gap-10">
    <div>
      <h2 id="check-heading" class="text-xl font-semibold tracking-tight sm:text-2xl">
        Check your installation
      </h2>
      <p class="my-3 leading-relaxed text-muted-foreground">
        Look for <code>spookd</code> online and resolve any failed checks before creating a VM.
      </p>
      <a href={guides + 'gettingstarted/'} class="sub-link">
        Start your first VM <ArrowRight aria-hidden="true" />
      </a>
    </div>
    <Commands lines={['spook service status', 'spook doctor']} />
  </section>
  <section id="upgrade" aria-labelledby="upgrade-heading" class="mt-10 border-t pt-9">
    <h2 id="upgrade-heading" class="text-xl font-semibold tracking-tight sm:text-2xl">
      Upgrade Spooktacular
    </h2>
    <p class="mt-3 mb-4 leading-relaxed text-muted-foreground">
      Save anything you need from ephemeral VMs before shutdown. Stop all guests and wait for active
      jobs to finish. If you installed with Homebrew, run these commands.
    </p>
    <Commands lines={['brew update', 'brew upgrade --cask spooktacular']} />
    <p class="mt-4 mb-3 leading-relaxed text-muted-foreground">
      For a direct install, verify and run the new package. Standalone ZIP installations can’t
      migrate automatically.
    </p>
    <a class="sub-link" href={installation}>
      Installation and upgrades <ArrowRight aria-hidden="true" />
    </a>
  </section>
  <section class="border-t py-10">
    <h2 class="text-2xl font-semibold tracking-tight">Looking for Server or Desktop?</h2>
    <p class="mt-3 mb-5 text-muted-foreground leading-relaxed">
      The public package installs the CLI, host service and connector on a Mac. Server runs
      separately on your private network. Desktop is a native app for Mac, iPad and iPhone. Both
      require private preview access.
    </p>
    <div class="flex flex-wrap gap-5">
      <a class="sub-link" href={server}>Server preview <ArrowRight /></a>
      <a class="sub-link" href={desktop}>Desktop source preview <ArrowRight /></a>
    </div>
  </section>
</div>
