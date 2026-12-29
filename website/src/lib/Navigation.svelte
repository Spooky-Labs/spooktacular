<script lang="ts">
  import { onMount } from 'svelte'
  import Brand from './Brand.svelte'
  import { Menu, ChevronDown } from '@lucide/svelte'
  import * as Sheet from '$lib/components/ui/sheet'
  import * as Popover from '$lib/components/ui/popover'
  import { buttonVariants } from '$lib/components/ui/button'
  import { Separator } from '$lib/components/ui/separator'
  import { links, downloads, features, server, desktop, roadmap, changelog } from './links'
  import ModeToggle from './ModeToggle.svelte'
  import Stars from './Stars.svelte'

  // A prerendered menu cannot respond to clicks until hydration finishes.
  let ready = $state(false)
  onMount(() => {
    ready = true
  })
  let mobile = $state(false)
  let opened = $state(false)
  import type { SitePage } from './pages'
  let {
    page,
    version,
    stars,
  }: { stars: number | null; page: SitePage | 'docs'; version?: string } = $props()
  const menu = [
    { title: 'Features', url: features, key: 'features' },
    { title: 'Server', url: server, key: 'server' },
    { title: 'Desktop', url: desktop, key: 'desktop' },
    { title: 'Roadmap', url: roadmap, key: 'roadmap' },
    { title: 'Changelog', url: changelog, key: 'changelog' },
    { title: 'Downloads', url: downloads, key: 'downloads' },
  ]
</script>

{#snippet pageLink(item: (typeof menu)[number])}
  <a
    class="inline-flex items-center gap-2 hover:text-foreground aria-[current=page]:text-foreground"
    href={item.url}
    aria-current={page === item.key ? 'page' : undefined}
    onclick={() => (mobile = false)}
  >
    {item.title}
    {#if item.key === 'downloads' && version}
      <span title="Latest CLI version" class="rounded border px-1.5 py-0.5 font-mono text-[11px] leading-4 text-signal">
        {version}
      </span>
    {/if}
  </a>
{/snippet}

{#snippet docLinks()}
  {#each links as item (item.title)}
    <a
      class="flex items-center gap-3 rounded-md p-3 hover:bg-accent focus-visible:bg-accent"
      href={item.url}
    >
      <item.icon class="size-5" aria-hidden="true" />
      <span class="flex flex-col">
        <strong class="text-sm font-medium">{item.title}</strong><small
          class="text-xs text-muted-foreground"
        >
          {item.note}
        </small>
      </span>
    </a>
  {/each}
{/snippet}

<header class="sticky top-0 z-20 border-b bg-background">
  <nav
    class="shell flex h-[68px] max-[440px]:w-[calc(100%-1.5rem)]! items-center gap-1 sm:gap-3 md:gap-5 lg:gap-8"
    aria-label="Main"
  >
    <a
      class="@container mr-auto min-w-0 w-48 max-[440px]:pr-2 py-2"
      href={import.meta.env.BASE_URL}
      aria-label={page === 'docs' ? 'Spooktacular home' : undefined}
    >
      <Brand />
    </a>
    <div
      class="hidden items-center gap-5 xl:gap-7 text-sm font-medium text-muted-foreground min-[1120px]:flex [&_a]:inline-flex [&_a]:items-center [&_a]:gap-1 [&_a:hover]:text-foreground"
    >
      {#each menu.slice(0, 3) as item (item.key)}{@render pageLink(item)}{/each}
      <Popover.Root bind:open={opened}>
        <Popover.Trigger
          disabled={!ready}
          aria-current={page === 'docs' ? 'page' : undefined}
          class="flex cursor-pointer items-center gap-1 hover:text-foreground"
        >
          Docs <ChevronDown size={15} aria-hidden="true" />
        </Popover.Trigger>
        <Popover.Content
          sideOffset={16}
          class="max-h-[var(--bits-popover-content-available-height)] w-[316px] overflow-y-auto p-2"
          aria-label="Documentation links"
        >
          {@render docLinks()}
        </Popover.Content>
      </Popover.Root>
      {#each menu.slice(3) as item (item.key)}{@render pageLink(item)}{/each}
    </div>
    <div class="flex items-center gap-1.5">
      <Stars {stars} />
      <ModeToggle />
    </div>
    <div class="min-[1120px]:hidden">
      <Sheet.Root bind:open={mobile}>
        <Sheet.Trigger
          disabled={!ready}
          class={buttonVariants({ variant: 'ghost', size: 'icon-lg' })}
          aria-label="Open navigation"
        >
          <Menu />
        </Sheet.Trigger>
        <Sheet.Content side="right" class="overflow-y-auto">
          <Sheet.Header>
            <Sheet.Title>Spooktacular</Sheet.Title>
            <Sheet.Description class="sr-only">Site links and documentation</Sheet.Description>
          </Sheet.Header>
          <!-- Grouped navigation adapted from the shadcn-svelte sidebar-03 block. -->
          <nav
            class="flex flex-col gap-5 px-5 pb-8 text-sm font-medium"
            aria-label="Mobile navigation"
          >
            {#each menu as item (item.title)}
              {@render pageLink(item)}
            {/each}
            <Separator />
            <div class="flex flex-col gap-4">
              <a href={links[0].url}>Docs</a>
              <ul class="flex flex-col gap-4 border-l pl-4 text-muted-foreground">
                {#each links.slice(1) as item (item.title)}
                  <li><a href={item.url}>{item.title}</a></li>
                {/each}
              </ul>
            </div>
          </nav>
        </Sheet.Content>
      </Sheet.Root>
    </div>
  </nav>
</header>
