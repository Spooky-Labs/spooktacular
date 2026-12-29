<script lang="ts">
  import {
    ArrowRight,
    ArrowUpRight,
    Server,
    Monitor,
    SquareTerminal,
    ShieldCheck,
  } from '@lucide/svelte'
  import { repository, installation, guides, server, desktop, type Release } from './links'
  import DesktopDownload from './DesktopDownload.svelte'
  import { beta, pull, registry, serverVersion, image, serverDigest } from './companions'
  import DownloadButton from './DownloadButton.svelte'
  import Commands from './Commands.svelte'
  import { brew, configure } from './setup'
  let { release }: { release: Release } = $props()
</script>

<div class="shell max-w-5xl py-10 sm:py-14 lg:py-16">
  <header class="mb-8 sm:mb-10">
    <h1 class="page-heading">Download Spooktacular<span class="text-signal">.</span></h1>
    <p class="section-lead mt-4">
      Start with the CLI on each Mac that runs VMs. To manage several Macs together, add Server and
      Desktop.
    </p>
    <nav aria-label="Choose a download" class="mt-5 flex flex-wrap gap-x-6 gap-y-3">
      <a href="#cli" class="sub-link">CLI &amp; service</a>
      <a href="#desktop" class="sub-link">Desktop for Mac</a>
      <a href="#server" class="sub-link">Server for Linux</a>
    </nav>
  </header>
  <section
    id="cli"
    class="grid gap-5 border-t py-7 sm:py-8 md:grid-cols-[1fr_2.25fr] md:gap-8"
    aria-labelledby="host-heading"
  >
    <div>
      <h2 class="flex items-center gap-3 text-2xl font-semibold tracking-tight" id="host-heading">
        <SquareTerminal aria-hidden="true" />CLI &amp; service
      </h2>
      <p class="mt-2 text-sm leading-relaxed text-muted-foreground">
        Apple Silicon · macOS 27+<br />Administrator access required
      </p>
      <p class="mt-2 text-sm leading-relaxed text-muted-foreground">
        {#if release}
          <span class="font-mono text-foreground">{release.version}</span>
          {#if release.published}
            · <time datetime={release.published}>
              {new Date(release.published).toLocaleDateString('en-US', {
                year: 'numeric',
                month: 'long',
                day: 'numeric',
                timeZone: 'UTC',
              })}
            </time>
          {/if}
        {/if}
      </p>
    </div>
    <div class="grid min-w-0 gap-4">
      <section aria-labelledby="brew-heading">
        <h3 class="font-semibold" id="brew-heading">Homebrew</h3>
        <p class="mt-2 mb-3 text-sm text-muted-foreground">
          Run as the Mac user who will manage the VMs. No signup required.
        </p>
        <Commands lines={[brew]} />
        <div class="flex flex-wrap gap-x-5 gap-y-3 mt-4">
          <a class="sub-link" href="https://brew.sh/">
            Get Homebrew <ArrowUpRight aria-hidden="true" />
          </a>
          <a class="sub-link" href="#upgrade">Upgrading? <ArrowRight aria-hidden="true" /></a>
        </div>
      </section>
      <section aria-label="macOS installer" class="border-t pt-4">
        <div class="flex items-center justify-between flex-wrap gap-3">
          <h3 class="font-semibold">Or install the signed package</h3>
          <DownloadButton {release} />
        </div>
        <div class="flex flex-wrap gap-x-5 gap-y-3 mt-4">
          <a class="sub-link" href={release?.notes ?? repository + '/releases/latest'}>
            Release notes <ArrowUpRight />
          </a>
          {#if release}<a href={release.checksum} class="sub-link">
              <ShieldCheck />Download checksum (SHA-256)
            </a>{/if}
        </div>
        <details class="mt-3">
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
              Open the package and follow the prompts in Installer. On first install only, run this
              as the existing Mac user who will manage the VMs. This starts the local service.
            </p>
            <Commands lines={[configure]} />
          </div>
        </details>
      </section>
    </div>
  </section>
  <section
    class="grid gap-5 border-t py-7 sm:py-8 md:grid-cols-[1fr_2.25fr] md:gap-8"
    id="desktop"
    aria-labelledby="desktop-heading"
  >
    <div>
      <h2
        class="flex items-center gap-3 text-2xl font-semibold tracking-tight"
        id="desktop-heading"
      >
        <Monitor aria-hidden="true" />Desktop
      </h2>
      <p class="mt-2 text-sm leading-relaxed text-muted-foreground">
        Apple Silicon · macOS 27+<br />Signed and notarized
      </p>
      <p class="mt-2 text-sm font-mono">{beta?.version ?? 'Mac beta'}</p>
    </div>
    <div class="min-w-0">
      <p class="leading-relaxed mb-4">
        See which Mac runs each VM and where your next build will fit. Try the built-in demo
        offline, or connect to Server.
      </p>
      <div class="flex flex-wrap items-center gap-4">
        <DesktopDownload />
        <a class="sub-link" href={desktop}>Explore Desktop <ArrowRight /></a>
      </div>
      <div class="flex flex-wrap gap-x-5 gap-y-3 mt-4">
        {#if beta}
          <a class="sub-link" href={beta.notes}>Beta notes <ArrowUpRight /></a>
          <a class="sub-link" href={beta.checksum}><ShieldCheck />Desktop checksum (SHA-256)</a>
        {/if}
        <a class="sub-link" href={guides + 'desktop/#privacy'}>Privacy</a>
      </div>
    </div>
  </section>
  <section
    class="grid gap-5 border-t py-7 sm:py-8 md:grid-cols-[1fr_2.25fr] md:gap-8"
    id="server"
    aria-labelledby="server-heading"
  >
    <div>
      <h2 class="flex items-center gap-3 text-2xl font-semibold tracking-tight" id="server-heading">
        <Server aria-hidden="true" />Server
      </h2>
      <p class="mt-2 text-sm leading-relaxed text-muted-foreground">
        Linux · arm64 or amd64<br />GitHub Container Registry
      </p>
      <p class="mt-2 text-sm font-mono">{serverVersion}</p>
    </div>
    <div class="min-w-0">
      <p class="leading-relaxed mb-4">
        Schedule VMs across your Macs. Pull the image without signing in, then configure TLS and
        enrollment on your private network.
      </p>
      <Commands lines={[pull]} />
      <div class="flex flex-wrap gap-x-5 gap-y-3 mt-4">
        <a class="sub-link" href={guides + 'server/'}>Set up Server <ArrowRight /></a>
        <a class="sub-link" href={server}>Explore Server</a>
        <a class="sub-link" href={registry}>View on GHCR <ArrowUpRight /></a>
      </div>
      <details class="mt-3">
        <summary class="cursor-pointer py-3 text-sm font-medium hover:underline">
          Pin this image by digest
        </summary>
        <Commands lines={['docker pull ' + image + '@' + serverDigest]} />
      </details>
    </div>
  </section>
  <div class="border-t pt-10">
    <section
      aria-labelledby="check-heading"
      class="grid items-start gap-5 sm:grid-cols-2 sm:gap-10"
    >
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
        Save anything you need from ephemeral VMs before shutdown. Stop all guests and wait for
        active jobs to finish. If you installed with Homebrew, run these commands.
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
  </div>
  <a class="sub-link mt-6" href={repository + '/releases'}>All releases <ArrowUpRight /></a>
</div>
