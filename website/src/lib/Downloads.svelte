<script lang="ts">
  import { ArrowRight, ArrowUpRight, FileCheck2, Package, Terminal } from '@lucide/svelte'
  import { Separator } from '$lib/components/ui/separator'
  import { repository, installation, type Release } from './links'
  import DownloadButton from './DownloadButton.svelte'
  import Commands from './Commands.svelte'
  import { brew, configure } from './setup'
  let { release }: { release: Release } = $props()
</script>

<section class="shell section-pad grid items-center gap-10 lg:grid-cols-[1.15fr_1fr] lg:gap-16">
  <div class="min-w-0">
    <p class="eyebrow">Downloads</p>
    <h1 class="page-heading">Download<br />Spooktacular<span class="text-signal">.</span></h1>
    <p class="section-lead mt-5">For Apple Silicon Macs running macOS 27 or later.</p>
    <div class="mt-7 flex flex-wrap items-center gap-5">
      <DownloadButton {release} />
      <a class="sub-link" href={release?.notes ?? repository + '/releases/latest'}>
        Release notes <ArrowUpRight aria-hidden="true" />
      </a>
    </div>
    {#if release}
      <p class="mt-4 text-sm text-muted-foreground">
        Signed and notarized .pkg · {(release.size / 1000000).toFixed(1)} MB
      </p>
    {/if}
  </div>

  <div class="min-w-0 overflow-hidden rounded-xl border bg-card">
    <div class="flex items-center gap-3 border-b px-5 py-4 text-sm font-medium">
      <Package class="size-5 text-signal" aria-hidden="true" />macOS package
      <span class="ml-auto font-mono text-xs text-muted-foreground">arm64</span>
    </div>
    <div class="grid gap-4 p-5 sm:p-6">
      {#if release}
        <span class="font-mono text-sm [overflow-wrap:anywhere]">{release.name}</span>
        {#if release.digest}
          <div>
            <p class="mb-2 font-mono text-xs text-muted-foreground">SHA-256</p>
            <code class="block max-w-[32ch] select-all break-all text-sm leading-relaxed">
              {release.digest}
            </code>
          </div>
        {/if}
        <a href={release.checksum} class="sub-link w-fit">
          <FileCheck2 class="text-signal" aria-hidden="true" /> Download checksum
        </a>
      {:else}
        <p class="text-sm leading-relaxed">
          Open the release on GitHub and download the .pkg and matching .pkg.sha256 file together.
        </p>
      {/if}
    </div>
    <div class="border-t bg-muted/30 px-5 py-4 text-sm text-muted-foreground">
      <a
        href={repository + '/releases'}
        class="inline-flex items-center gap-2 hover:text-foreground"
      >
        All releases on GitHub <ArrowUpRight size={16} aria-hidden="true" />
      </a>
    </div>
  </div>
</section>
<Separator />
<section class="shell section-pad grid items-start gap-8 lg:grid-cols-[2fr_3fr] lg:gap-16">
  <div>
    <h2 class="section-title">Install the package</h2>
    <p class="section-lead mt-4">
      Use an administrator account to install. On first install, register the user who will manage
      the VMs.
    </p>
    <a class="sub-link mt-5" href={installation}>
      Installation and upgrades <ArrowRight aria-hidden="true" />
    </a>
  </div>
  <div class="grid min-w-0 gap-6">
    {#if release}
      <div class="grid gap-3">
        <h3 class="font-semibold tracking-tight">1. Verify the download</h3>
        <p class="text-sm leading-relaxed text-muted-foreground">
          Save the package and checksum together. In Terminal, run both checks from that folder.
        </p>
        <Commands
          lines={[
            'shasum -a 256 -c ' + release.name + '.sha256',
            'pkgutil --check-signature ' + release.name,
          ]}
        />
        <p class="text-sm leading-relaxed text-muted-foreground">
          Look for OK and a trusted Developer ID Installer signature with team ID <code>
            4AM5US9G8B
          </code> before opening the package.
        </p>
      </div>
    {/if}
    <div class="grid gap-3">
      <h3 class="font-semibold tracking-tight">
        {release ? '2. ' : ''}Install and register your account
      </h3>
      <p class="text-sm leading-relaxed text-muted-foreground">
        After verifying the package, open it in Installer. When it finishes, run this once as the
        user who will manage the VMs.
      </p>
      <Commands lines={[configure]} />
    </div>
    <div class="grid gap-3">
      <h3 class="font-semibold tracking-tight">{release ? '3. ' : ''}Check the host</h3>
      <Commands lines={['spook service status', 'spook doctor']} />
    </div>
  </div>
</section>
<Separator />
<section class="shell section-pad grid items-start gap-6 lg:grid-cols-[2fr_3fr] lg:gap-16">
  <h2 class="section-title">Prefer Homebrew?</h2>
  <div class="grid min-w-0 gap-3">
    <div class="flex items-center gap-2 font-semibold tracking-tight">
      <Terminal size={18} class="text-signal" aria-hidden="true" />Install from Terminal
    </div>
    <p class="text-sm leading-relaxed text-muted-foreground">
      Choose this method if you work over SSH. The cask registers your account during the first
      install.
    </p>
    <Commands lines={[brew]} />
  </div>
</section>
