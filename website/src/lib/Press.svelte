<script lang="ts">
  import { ArrowUpRight, Check, Copy, Download, FileText } from '@lucide/svelte'
  import { Button } from './components/ui/button'
  import * as Tabs from './components/ui/tabs'
  import { home, license, server, desktop, repository, changelog } from './links'
  import { product, company, brands, layouts, palette } from './press.mjs'
  const kit = home + 'press-kit/'
  let layout = $state('horizontal')
  let copied = $state('')
  let failed = $state(false)
  async function copy(text: string) {
    try {
      await navigator.clipboard.writeText(text)
      copied = text
      failed = false
    } catch {
      failed = true
      copied = ''
    }
  }
</script>

<div class="shell">
  <section class="section-pad grid items-center gap-10 border-b md:grid-cols-[1.1fr_1fr]">
    <div>
      <p class="eyebrow">Spooky Labs Inc.</p>
      <h1 class="page-heading">Press kit</h1>
      <p class="mt-5 max-w-md text-lg leading-relaxed text-muted-foreground">
        Logos, screenshots and background on Spooktacular for articles, talks and project pages.
      </p>
      <div class="mt-7 flex flex-wrap items-center gap-3">
        <Button size="lg" href={kit + 'Spooktacular-press-kit.zip'} download>
          <Download data-icon="inline-start" /> Download kit
          <span class="font-mono text-xs opacity-80">ZIP</span>
        </Button>
        <Button size="lg" variant="outline" href={kit + 'Spooktacular-brand-guide.pdf'}>
          <FileText data-icon="inline-start" /> Brand guide
          <span class="font-mono text-xs text-muted-foreground">PDF</span>
        </Button>
      </div>
      <p class="mt-4 text-sm text-muted-foreground">
        Includes SVG, PNG and EPS files, plus partner badges.
      </p>
    </div>
    <div aria-hidden="true" class="grid grid-cols-2 overflow-hidden rounded-2xl border">
      {#each ['black', 'white'] as color}
        <div
          class="specimen grid aspect-[4/5] place-items-center bg-white text-black even:bg-black even:text-white"
        >
          <img
            class="w-3/5"
            src={kit + 'spooktacular-mark-' + color + '.svg'}
            width="128"
            height="128"
            alt=""
          />
        </div>
      {/each}
    </div>
  </section>

  <section class="section-pad border-b">
    <h2 class="section-title">Logos</h2>
    <p class="mt-3 max-w-2xl leading-relaxed text-muted-foreground">
      The rounded square identifies Spooktacular. Use the standalone ghost for Spooky Labs Inc.
      Leave a quarter of the symbol’s height clear on every side.
    </p>
    <Tabs.Root bind:value={layout} class="mt-7 gap-5">
      <Tabs.List aria-label="Logo layout" class="max-w-full">
        {#each Object.entries(layouts) as [key, label]}
          <Tabs.Trigger value={key} class="px-1.5 text-xs sm:px-4 sm:text-sm">{label}</Tabs.Trigger>
        {/each}
      </Tabs.List>
      {#each Object.entries(layouts) as [key, label]}
        <Tabs.Content value={key}>
          <div class="grid gap-7 md:grid-cols-2">
            {#each Object.entries(brands) as [id, name]}
              <div>
                <h3 class="mb-3 font-medium">{name}</h3>
                <div class="overflow-hidden rounded-xl border">
                  {#each ['black', 'white'] as color}
                    {@const file = kit + id + '-' + key + '-' + color}
                    <div
                      class="flex flex-col items-center gap-3 px-5 py-5 bg-white text-black even:bg-black even:text-white sm:flex-row sm:justify-between sm:px-8"
                    >
                      <div class="grid h-28 w-full max-w-72 place-items-center">
                        <img
                          class="max-h-24 max-w-full"
                          src={file + '.svg'}
                          alt={name + ' ' + label + ', ' + color}
                        />
                      </div>
                      <div class="flex gap-3 sm:flex-col">
                        {#each ['svg', 'png'] as format}
                          <a
                            class="inline-flex min-h-8 items-center gap-1.5 rounded-md border border-current/25 px-3 font-mono text-xs uppercase hover:bg-current/10"
                            href={file + '.' + format}
                            download
                            aria-label={`Download ${name} ${color} ${label} ${format.toUpperCase()}`}
                          >
                            <Download size={14} aria-hidden="true" />{format}
                          </a>
                        {/each}
                      </div>
                    </div>
                  {/each}
                </div>
              </div>
            {/each}
          </div>
        </Tabs.Content>
      {/each}
    </Tabs.Root>
  </section>

  <section class="section-pad grid gap-10 border-b lg:grid-cols-[1fr_2fr]">
    <div>
      <h2 class="section-title">In brief</h2>
      <p class="mt-4 text-muted-foreground leading-relaxed">
        The press kit describes the public Mac package. <a class="underline" href={server}>
          Spooktacular Server
        </a>
        coordinates multiple Macs. <a class="underline" href={desktop}>Spooktacular Desktop</a> manages
        them from a Mac. Server ships as a Linux container and Desktop is available as a macOS beta.
      </p>
      <div class="mt-6 flex flex-col items-start gap-3 text-sm">
        {#each [['Spooky Labs Inc.', 'https://spookylabs.ai/'], ['GitHub', repository], ['Release history', changelog], ['MIT License', license]] as [name, url]}
          <a class="flex items-center gap-1 underline-offset-4 hover:underline" href={url}>
            {name}
            <ArrowUpRight size={15} aria-hidden="true" />
          </a>
        {/each}
      </div>
    </div>
    <div class="space-y-8">
      {#each [[brands.spooktacular, product], ['Spooky Labs Inc.', company]] as [label, text]}
        <div>
          <div class="flex items-center justify-between gap-2">
            <h3 class="text-xl font-semibold tracking-tight">{label}</h3>
            <Button
              variant="outline"
              size="sm"
              onclick={() => copy(text)}
              aria-label={'Copy ' + label + ' overview'}
            >
              {#if copied === text}<Check data-icon="inline-start" />Copied{:else}<Copy
                  data-icon="inline-start"
                />Copy{/if}
            </Button>
          </div>
          <p class="mt-2 text-base leading-relaxed text-muted-foreground md:text-lg">{text}</p>
        </div>
      {/each}
      <span role="status" class:sr-only={!failed}>
        {failed ? 'Select and copy the paragraph manually.' : copied ? 'Copied to clipboard.' : ''}
      </span>
    </div>
  </section>

  <section class="section-pad border-b">
    <h2 class="section-title">Product images</h2>
    <p class="mt-3 text-muted-foreground">
      The Spooktacular website in light and dark mode. Credit Spooky Labs Inc.
    </p>
    <div class="mt-7 grid gap-6 sm:grid-cols-2">
      {#each ['light', 'dark'] as mode}
        {@const file = kit + 'spooktacular-' + mode + '.png'}
        <a href={file} download class="group">
          <img
            class="rounded-xl border"
            width="2880"
            height="1400"
            loading="lazy"
            src={file}
            alt={'Spooktacular homepage in ' + mode + ' mode'}
          />
          <span class="mt-3 flex items-center justify-between text-sm">
            <span class="flex items-center gap-2 group-hover:underline underline-offset-4">
              <Download size={16} aria-hidden="true" />Download PNG
            </span>
            <span class="font-mono text-xs text-muted-foreground">2880 × 1400</span>
          </span>
        </a>
      {/each}
    </div>
    <div class="mt-10 flex flex-wrap items-center gap-6 rounded-xl border p-5 sm:p-8">
      <video
        class="w-full rounded-lg bg-black sm:w-1/2"
        aria-label="One Mac mini host splits into two wireframe virtual Macs. Silent animation."
        width="1920"
        height="1080"
        muted
        playsinline
        controls
        preload="metadata"
        src={kit + 'spooktacular.mp4'}
      ></video>
      <div>
        <h3 class="text-xl font-semibold tracking-tight">One host, two virtual Macs</h3>
        <p class="my-3 text-sm text-muted-foreground">6 seconds · 1080p · 30 fps · Silent</p>
        <Button variant="outline" href={kit + 'spooktacular.mp4'} download>
          <Download data-icon="inline-start" /> Download MP4
        </Button>
      </div>
    </div>
  </section>
  <section class="section-pad grid gap-8 md:grid-cols-2">
    <div>
      <h2 class="section-title">Type and color</h2>
      <p class="mt-4 max-w-md leading-relaxed text-muted-foreground">
        Use <a class="text-foreground underline underline-offset-4" href="https://vercel.com/font">
          Geist
        </a> for headings and body text, and Geist Mono for commands. Reserve pine and mint for prompts
        and status indicators.
      </p>
    </div>
    <div class="grid grid-cols-2 gap-4 sm:grid-cols-4">
      {#each palette as [name, hex]}
        <div>
          <div class="mb-3 h-20 rounded-lg border" style:background-color={hex}></div>
          <p class="text-sm font-medium">{name}</p>
          <p class="mt-1 font-mono text-xs text-muted-foreground">{hex}</p>
        </div>
      {/each}
    </div>
  </section>
</div>

<style>
  .specimen {
    --line: color-mix(in srgb, currentColor 17%, transparent);
    background-image:
      linear-gradient(var(--line) 1px, transparent 1px),
      linear-gradient(90deg, var(--line) 1px, transparent 1px);
    background-size: 20% 16%;
    background-position: -1px 50%;
  }
  .specimen img {
    outline: 1px dashed color-mix(in srgb, currentColor 34%, transparent);
    outline-offset: 12px;
  }
</style>
