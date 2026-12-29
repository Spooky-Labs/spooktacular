<script lang="ts">
  import Meta from './Meta.svelte'
  import Scene from './Scene.svelte'
  import Workflow from './Workflow.svelte'
  import Study from './Study.svelte'
  import {
    ArrowRight,
    ArrowLeft,
    BookOpen,
    Cloud,
    Gauge,
    Terminal,
    HardDrive,
    Network,
    Server,
    Monitor,
    FileCode,
    Layers,
    Power,
    Box,
    Braces,
    KeyRound,
    Download,
    Play,
    Search,
    GraduationCap,
    ChevronRight,
  } from '@lucide/svelte'
  import { Button } from './components/ui/button'
  import { Input } from './components/ui/input'
  import { docs, repository } from './links'
  import Footer from './Footer.svelte'
  type Page = {
    route: string
    source: string
    canonical: string
    pageTitle: string
    title: string
    description: string
    parent: string
    kind: string
    html: string
    lead: string
    toc: { text: string; anchor: string }[]
  }
  let { doc }: { doc: Page } = $props()
  const guide = 'documentation/spooktacular/'
  const root = 'documentation/spookcore'
  const tutorial = 'tutorials/spooktacular'
  const groups = [
    {
      title: 'Getting started',
      items: [
        { name: 'Overview', icon: BookOpen, path: '', art: 'host' },
        { name: 'Installation', icon: Download, path: guide + 'installation', art: 'install' },
        { name: 'First virtual Mac', icon: Play, path: guide + 'gettingstarted', art: 'first' },
        { name: 'Preflight tutorial', icon: GraduationCap, path: tutorial, art: 'preflight' },
        { name: 'Import Linux', icon: HardDrive, path: guide + 'linux', art: '' },
        { name: 'Migration', icon: ArrowRight, path: guide + 'migration', art: '' },
      ],
    },
    {
      title: 'Operations',
      items: [
        { name: 'Deploy on AWS', icon: Cloud, path: guide + 'aws', art: 'host' },
        { name: 'Benchmarking', icon: Gauge, path: guide + 'benchmarking', art: 'benchmark' },
        { name: 'SSH and CI', icon: KeyRound, path: guide + 'guestaccess', art: 'stage' },
        { name: 'Shutdown and restart', icon: Power, path: guide + 'lifecycle', art: '' },
        { name: 'Snapshots and templates', icon: Layers, path: guide + 'storage', art: 'stack' },
        { name: 'OCI registry', icon: Cloud, path: guide + 'registry', art: 'registry' },
        {
          name: 'Independent disks',
          icon: HardDrive,
          path: guide + 'independentstorage',
          art: 'disks',
        },
        { name: 'Runner setup', icon: Box, path: guide + 'environments', art: '' },
      ],
    },
    {
      title: 'Server and Desktop · Preview',
      items: [
        { name: 'Set up Server', icon: Server, path: guide + 'server', art: '' },
        { name: 'Use Desktop', icon: Monitor, path: guide + 'desktop', art: '' },
        { name: 'Launch templates', icon: FileCode, path: guide + 'launchtemplates', art: '' },
      ],
    },
    {
      title: 'Testing',
      items: [
        { name: 'EC2 Mac checklist', icon: Cloud, path: guide + 'ec2-retest', art: '' },
        { name: 'EBS recovery', icon: HardDrive, path: guide + 'ec2-storage', art: '' },
        { name: 'Server testing (preview)', icon: Network, path: guide + 'servertesting', art: '' },
      ],
    },
    {
      title: 'Reference',
      items: [
        { name: 'Commands', icon: Terminal, path: guide + 'commands', art: '' },
        { name: 'Architecture', icon: Network, path: guide + 'architecture', art: '' },
        { name: 'Concurrency', icon: Network, path: guide + 'swift-concurrency', art: '' },
        { name: 'Implementation', icon: Braces, path: root, art: '' },
      ],
    },
  ]
  const items = groups.flatMap((g) => g.items)
  const selected = $derived(
    items.findIndex((i) => doc.route === i.path || doc.route.startsWith(i.path + '/')),
  )
  const current = $derived(items[selected])
  const url = (path: string) => docs + (path ? path + '/' : '')
  const overview = $derived(doc.route === '')
  const api = $derived(doc.route.startsWith(root))
  const routes = [
    {
      key: 'storage',
      name: 'Start from a clean template',
      detail: 'Capture a template before first boot. Use an ephemeral clone for each job.',
      art: 'branch',
    },
    {
      key: 'aws',
      name: 'Deploy on AWS',
      detail: 'Choose an EBS layout, check access from the service and test guest networking.',
      art: 'disks',
    },
    {
      key: 'architecture',
      name: 'How a VM starts',
      detail: 'Follow a script from your shell to the guest disk and through first boot.',
      art: 'stage',
    },
  ]
</script>

<Meta path={doc.canonical} title={doc.pageTitle} description={doc.description} />
<main id="main" class="book shell">
  <aside class="rail">
    <div class="finder" hidden>
      <Search size={15} aria-hidden="true" />
      <Input
        class="pl-9"
        type="search"
        id="doc-search"
        placeholder="Search docs"
        aria-label="Search docs"
        autocomplete="off"
      />
      <div hidden id="matches" aria-live="polite"></div>
    </div>
    {#snippet nav()}
      <nav aria-label="Handbook">
        {#each groups as group}
          <h2>{group.title}</h2>
          {#each group.items as item}
            <a href={url(item.path)} aria-current={item === current ? 'page' : undefined}>
              <item.icon size={15} aria-hidden="true" />{item.name}
            </a>
          {/each}
        {/each}
      </nav>
    {/snippet}
    <div class="wide-nav">{@render nav()}</div>
    <details class="small-nav"><summary>Browse docs</summary>{@render nav()}</details>
  </aside>
  <article class:overview class:api>
    {#if overview}
      <div class="intro-doc">
        <div>
          <div class="eyebrow">Spooktacular</div>
          <h1>Documentation<span class="text-signal">.</span></h1>
          <p class="lead">
            Start on one Apple Silicon Mac, distribute a VM template through a registry or connect
            multiple Macs with the Server and Desktop previews.
          </p>
          <div class="mt-6 flex flex-wrap gap-2">
            <Button href={url(guide + 'installation')}>
              Install Spooktacular <ArrowRight data-icon="inline-end" />
            </Button>
            <Button href={url(guide + 'commands')} variant="outline">Commands</Button>
          </div>
        </div>
        <Scene name="host" label="Two macOS guests running on one physical Mac mini." />
      </div>
      <section class="start">
        <h2>Start your first VM</h2>
        <p>
          These steps create a macOS guest using Homebrew. For Linux, <a
            href={url(guide + 'linux')}
          >
            import an installed ARM64 disk
          </a>. If Spooktacular is already installed, compare <code>spook --version</code> with the
          <a href={repository + '/releases/latest'}>latest release</a>
          and <a href={url(guide + 'migration')}>review migration steps</a> before upgrading.
        </p>
        <p>
          On an Apple Silicon Mac running macOS 27 or later, open Terminal or SSH into the host.
          Choose an unused VM name. <code>spook create</code> downloads a compatible restore image
          from Apple if needed. For unattended setup,
          <a href={url(guide + 'guestaccess')}>choose a script or public key</a> before creating the VM.
        </p>
        <div class="listing" data-language="shell">
          <pre><code
              >{'brew install --cask spooky-labs/tap/spooktacular\nspook doctor\nspook create dev\nspook run dev\nspook ip dev'}</code
            ></pre>
        </div>
        <p>
          Homebrew may ask for your Mac login password. Choose a separate guest password at first
          boot. Check the reserved address before using your own SSH client. Run <code>
            spook ps
          </code> in another host shell to check the VM. You can close the original terminal.
        </p>
        <a href={url(guide + 'gettingstarted')}>Connect to the guest <ArrowRight size={16} /></a>
      </section>
      <section class="routes">
        {#each routes as route}
          <a href={url(guide + route.key)}>
            <Scene name={route.art} />
            <h2>{route.name} <ChevronRight size={16} /></h2>
            <p>{route.detail}</p>
          </a>
        {/each}
      </section>
      <section class="start">
        <h2>Use more than one Mac</h2>
        <p>
          <a href={url(guide + 'registry')}>Publish a template to an OCI registry</a> and create independent
          VMs on other Macs with the public CLI.
        </p>
        <p>
          With private preview access, <a href={url(guide + 'server')}>set up Server</a> and
          <a href={url(guide + 'desktop')}>connect Desktop</a>. Then
          <a href={url(guide + 'launchtemplates')}>preview a group of VMs</a> before starting them.
        </p>
      </section>
    {:else}
      <div class="crumbs">
        <a href={docs}>Docs</a><ChevronRight size={13} />
        {#if api && doc.parent}{@html doc.parent}{:else}{current?.name ?? doc.kind}{/if}
      </div>
      <div class="chapter-head" class:illustrated={current?.art}>
        <div>
          <h1>{doc.title}</h1>
          {#if doc.lead}<p class="lead">{@html doc.lead}</p>{/if}
        </div>
        {#if current?.art}<Study name={current.art} title={current.name} />{/if}
      </div>
      {#if doc.toc.length}
        <details class="local-mobile"><summary>On this page</summary>{@render contents()}</details>
      {/if}
      {#if doc.route === guide + 'environments'}<Workflow name="runner" />{/if}
      <div class="prose-doc">{@html doc.html}</div>
      <nav aria-label="Adjacent chapters" class="adjacent">
        {#if selected > 0}<a href={url(items[selected - 1].path)}>
            <ArrowLeft size={15} />{items[selected - 1].name}
          </a>{/if}
        {#if selected >= 0 && items[selected + 1]}<a href={url(items[selected + 1].path)}>
            {items[selected + 1].name}<ArrowRight size={15} />
          </a>{/if}
      </nav>
    {/if}
  </article>
  {#snippet contents()}
    {#each doc.toc as item}<a href={'#' + item.anchor}>{item.text}</a>{/each}
  {/snippet}
  {#if !overview}
    <aside class="page-nav">
      <nav aria-label="On this page">
        {#if doc.toc.length}<h2>On this page</h2>
          {@render contents()}{/if}
        <a class="source" href={repository + '/blob/main/' + doc.source}> View source ↗ </a>
      </nav>
    </aside>
  {/if}
</main>
<Footer />
