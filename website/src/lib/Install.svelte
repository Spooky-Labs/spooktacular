<script lang="ts">
  import { ArrowRight } from '@lucide/svelte'
  import * as Tabs from '$lib/components/ui/tabs'
  import { guides, installation, downloads, type Release } from './links'
  import Commands from './Commands.svelte'
  import DownloadButton from './DownloadButton.svelte'
  import { brew } from './setup'
  let { release }: { release: Release } = $props()
  const checks = ['spook service status', 'spook doctor']
  const guest = ['spook create dev', 'spook run dev', 'spook ip dev']
</script>

<section
  id="install"
  aria-labelledby="install-heading"
  class="shell section-pad grid items-start gap-9 lg:grid-cols-[2fr_3fr] lg:gap-16"
>
  <div class="flex min-w-0 max-w-md flex-col items-start gap-5">
    <h2 id="install-heading" class="section-title">Install Spooktacular</h2>
    <p class="section-lead">
      Start on an Apple Silicon Mac running macOS 27 or later. You’ll need administrator access and
      space for Apple’s restore image and the VM.
    </p>
    <a
      href={guides + 'gettingstarted/'}
      class="inline-flex items-center gap-1.5 text-sm font-medium underline-offset-4 hover:underline"
    >
      First VM guide <ArrowRight class="size-4 text-signal" aria-hidden="true" />
    </a>
    <p class="mt-2 text-sm leading-relaxed text-muted-foreground">
      <strong class="font-medium text-foreground">Upgrading?</strong> Save any files from disposable
      VMs before shutdown. Stop all guests and wait for active jobs to finish. For Homebrew
      installs, run
      <code>brew upgrade --cask spooktacular</code>. The installer can’t migrate a standalone ZIP.
      <a class="underline underline-offset-4" href={installation}> Read the upgrade guide </a>.
    </p>
  </div>

  <div class="flex min-w-0 flex-col gap-7">
    <Tabs.Root value="brew" class="min-w-0 gap-5">
      <Tabs.List variant="line" aria-label="Installation method" class="border-b">
        <Tabs.Trigger value="brew" class="px-3">Homebrew</Tabs.Trigger>
        <Tabs.Trigger value="package" class="px-3">Download</Tabs.Trigger>
      </Tabs.List>
      <Tabs.Content value="brew">
        <p class="mb-3 leading-relaxed text-muted-foreground">
          Run this as the Mac user who will manage your VMs. If prompted, enter your Mac login
          password to install the background service.
        </p>
        <Commands lines={[brew]} />
      </Tabs.Content>
      <Tabs.Content value="package">
        <div class="grid gap-4">
          <div class="flex flex-wrap items-center gap-5">
            <DownloadButton {release} />
            <a href={downloads} class="sub-link">
              Checksum and release notes <ArrowRight aria-hidden="true" />
            </a>
          </div>
          <p class="leading-relaxed text-muted-foreground">
            Follow the <a
              class="font-medium text-foreground underline underline-offset-4"
              href={installation}
            >
              installation guide
            </a>
            to verify the package and set up the local service.
          </p>
        </div>
      </Tabs.Content>
    </Tabs.Root>

    <div class="grid gap-3">
      <h3 class="text-lg font-semibold tracking-tight">Check the host</h3>
      <Commands lines={checks} />
      <p class="text-sm leading-relaxed text-muted-foreground">
        Confirm that <code>spookd</code> is online and resolve any failed checks before continuing.
      </p>
    </div>

    <div class="grid gap-3">
      <h3 class="text-lg font-semibold tracking-tight">Start a macOS VM</h3>
      <p class="text-sm leading-relaxed text-muted-foreground">
        Choose an unused name such as <code>dev</code>. The first command downloads macOS if needed
        and installs it. For this interactive example, set the guest password at first boot.
      </p>
      <Commands lines={guest} />
      <p class="text-sm leading-relaxed text-muted-foreground">
        Use the reserved address with your own SSH client once Remote Login is ready. Verify the guest fingerprint on first login.
      </p>
    </div>
  </div>
</section>
