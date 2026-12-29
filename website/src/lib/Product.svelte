<script lang="ts">
  import { ArrowRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { server, desktop, guides, downloads } from './links'
  import Inventory from './Inventory.svelte'
  import Placement from './Placement.svelte'

  let { page }: { page: 'server' | 'desktop' } = $props()
  const isServer = $derived(page === 'server')
  const steps = $derived(
    isServer
      ? [
          {
            title: 'Connect one Mac',
            text: 'Run Server on your private network. Enroll a Mac and run spook connect as its registered operator. The Mac opens an outbound connection and reports its guests. You can start with inventory alone.',
            url: guides + 'server/',
            link: 'Enroll a Mac',
          },
          {
            title: 'Prepare a pool of hosts',
            text: 'Put the same template on each eligible Mac. Approve a profile locally and pin it to the source VM on that host. For larger pools, distribute the template through a private OCI registry.',
            url: guides + 'registry/',
            link: 'Share a template',
          },
          {
            title: 'Review placement before launch',
            text: 'Choose a pool in Desktop and preview a YAML or TOML request. Server checks profiles, CPU, memory and disk. It packs macOS guests first, then fits Linux guests into remaining capacity.',
            url: guides + 'launchtemplates/',
            link: 'Write a launch template',
          },
        ]
      : [
          {
            title: 'Start with the demo',
            text: 'Open the project in Xcode and run the sample cluster on your Mac or a simulator. Pick a VM, jump to its physical Mac and see which other guests share the host.',
            url: guides + 'desktop/',
            link: 'Try the demo',
          },
          {
            title: 'Add your servers',
            text: 'Connect with a separate device token for each server. A viewer can inspect all reporting Macs. Open a Mac to follow CPU, memory and disk activity. Network and EC2 details appear only when the host shares them.',
            url: guides + 'server/',
            link: 'Set up viewer access',
          },
          {
            title: 'Plan a launch',
            text: 'With operator access, select Macs and open a launch template. Edit the file in Desktop, check each proposed placement and follow the VMs as they start. Pause new starts on a Mac before maintenance.',
            url: guides + 'launchtemplates/',
            link: 'Preview your first launch',
          },
        ],
  )
</script>

<section class="shell section-pad grid items-center gap-10 lg:grid-cols-[1fr_1.05fr] lg:gap-14">
  <div>
    <p class="eyebrow">Private {isServer ? 'preview' : 'source preview'}</p>
    <h1 class="page-heading">
      Spooktacular {isServer ? 'Server' : 'Desktop'}<span class="text-signal">.</span>
    </h1>
    <p class="section-lead mt-5 max-w-lg">
      {isServer
        ? 'Request a group of VMs across your Macs. Server finds room for each guest and shows you where it will run before you launch.'
        : 'Find the Mac behind any VM. Check host capacity, inspect running guests and launch a group of VMs from your Mac, iPad or iPhone.'}
    </p>
    <div class="mt-7 flex flex-wrap gap-3">
      <Button href={guides + page + '/'}>
        {isServer ? 'Set up Server' : 'Try Desktop'}<ArrowRight data-icon="inline-end" />
      </Button>
      <Button href={isServer ? desktop : server} variant="outline">
        {isServer ? 'Explore Desktop' : 'Explore Server'}
      </Button>
    </div>
  </div>
  <figure class="w-full max-w-xl min-w-0 mx-auto">
    {#if isServer}<Placement />{:else}<Inventory />{/if}
    <figcaption class="mt-5 text-center text-sm text-muted-foreground">
      {isServer
        ? 'Placement example · Alder starts with one VM. Birch is empty.'
        : 'Interactive example · Choose a Mac to see its guests.'}
    </figcaption>
  </figure>
</section>
<div class="border-y bg-muted/20">
  <section class="shell section-pad">
    <h2 class="section-title">
      {isServer ? 'From one Mac to a cluster' : 'From the demo to your own Macs'}
    </h2>
    <ol class="grid gap-9 md:grid-cols-3 mt-10">
      {#each steps as step, i}
        <li class="flex flex-col items-start">
          <span class="eyebrow" aria-hidden="true">0{i + 1}</span>
          <h3 class="font-semibold tracking-tight text-xl">{step.title}</h3>
          <p class="text-muted-foreground mt-2 mb-5 leading-relaxed grow">{step.text}</p>
          <a class="sub-link" href={step.url}>{step.link} <ArrowRight /></a>
        </li>
      {/each}
    </ol>
    {#if isServer}
      <div class="mt-10 pt-7 border-t grid items-baseline gap-3 md:grid-cols-[1fr_2fr]">
        <h3 class="font-semibold tracking-tight text-xl">Running GitHub Actions?</h3>
        <p class="text-muted-foreground leading-relaxed">
          Use a dedicated runner profile for the <a
            class="underline underline-offset-4"
            href={guides + 'servertesting/#plan-a-live-pilot'}
          >
            scale set pilot
          </a>. Server handles just-in-time registration. Keep the GitHub App key on Server and
          restrict the pilot to a trusted private repository.
        </p>
      </div>
    {:else}
      <div class="mt-10 pt-7 border-t grid items-baseline gap-3 md:grid-cols-[1fr_2fr]">
        <h3 class="font-semibold tracking-tight text-xl">Why is a slot held?</h3>
        <p class="text-muted-foreground leading-relaxed">
          Choose Spruce in the example. It’s still running a VM, but scheduling is paused. Its
          second slot stays unavailable until an operator resumes scheduling. <a
            class="underline underline-offset-4"
            href={guides + 'desktop/#read-capacity-and-activity'}
          >
            Read the capacity guide
          </a>.
        </p>
      </div>
    {/if}
  </section>
</div>
<section class="shell section-pad grid md:grid-cols-[2fr_3fr] gap-6">
  <h2 class="section-title">Preview access</h2>
  <div class="grid gap-4 justify-items-start">
    <p class="section-lead">
      {isServer
        ? 'Preview members can download Linux builds for arm64 and amd64. Run one active server. Add PostgreSQL to keep scheduling records across restarts.'
        : 'Preview members build Desktop from source with Xcode 27.3. The app runs on macOS, iOS and iPadOS 27 or later. There’s no public App Store build yet.'}
    </p>
    <p class="section-lead">
      The public Mac installer includes the CLI, the local service and the connector. You can run
      VMs on one Mac without either preview.
    </p>
    <a class="sub-link" href={downloads}>Get the Mac installer <ArrowRight /></a>
  </div>
</section>
