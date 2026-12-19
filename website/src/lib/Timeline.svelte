<script lang="ts">
  import {
    ArrowUpRight,
    ChevronDown,
    GitCommitHorizontal,
    ListFilter,
    ListCollapse,
    List,
    Search,
  } from '@lucide/svelte'
  import { Button, buttonVariants } from './components/ui/button'
  import { Input } from './components/ui/input'
  import * as Menu from './components/ui/dropdown-menu'
  import { repository } from './links'
  import ReleaseGuide from './ReleaseGuide.svelte'
  import Markdown from './Markdown.svelte'
  import { highlights, type ReleaseEntry } from './highlights'

  let { history, loading, failed }: { history: ReleaseEntry[]; loading: boolean; failed: boolean } =
    $props()
  const dates = new Intl.DateTimeFormat('en-US', { dateStyle: 'medium', timeZone: 'UTC' })
  const rows = $derived(history.map((entry) => ({ ...entry, ...highlights(entry) })))
  const topics = $derived([...new Set(rows.flatMap((row) => row.topics))].sort())
  let topic = $state('')
  let query = $state('')
  let compact = $state(false)
  const shown = $derived(
    rows.filter(
      (row) =>
        (!topic || row.topics.includes(topic)) &&
        [row.tag, row.name, row.body, row.kind, ...row.topics]
          .join(' ')
          .toLowerCase()
          .includes(query.trim().toLowerCase()),
    ),
  )
  const newest = $derived(history.find((entry) => !entry.prerelease)?.tag)
</script>

<div class="timeline" class:compact>
  <div class="toolbar">
    <div class="flex items-center gap-2">
      <GitCommitHorizontal class="size-5 text-signal" aria-hidden="true" />
      <span class="font-medium">Release history</span>
      <span class="ml-1 font-mono text-xs text-muted-foreground" aria-live="polite">
        {shown.length}{shown.length === history.length ? '' : ' / ' + history.length}
        {history.length === 1 ? 'release' : 'releases'}
      </span>
    </div>
    <div class="filters flex items-center gap-2">
      <div class="relative min-w-0 flex-1">
        <Search
          class="pointer-events-none absolute top-2 left-2.5 size-4 text-muted-foreground"
          aria-hidden="true"
        />
        <Input
          type="search"
          class="pl-8"
          placeholder="Search releases"
          aria-label="Search releases"
          bind:value={query}
        />
      </div>
      <Menu.Root>
        <Menu.Trigger
          class={buttonVariants({ variant: 'outline' })}
          aria-label={'Filter by topic: ' + (topic || 'All topics')}
        >
          <ListFilter data-icon="inline-start" />{topic || 'All topics'}<ChevronDown
            data-icon="inline-end"
          />
        </Menu.Trigger>
        <Menu.Content align="end" class="max-h-80 min-w-44 overflow-y-auto">
          <Menu.RadioGroup bind:value={topic}>
            <Menu.RadioItem closeOnSelect value="">All topics</Menu.RadioItem>
            <Menu.Separator />
            {#each topics as t}
              <Menu.RadioItem closeOnSelect value={t}>{t}</Menu.RadioItem>
            {/each}
          </Menu.RadioGroup>
        </Menu.Content>
      </Menu.Root>
      <Button
        variant="outline"
        size="icon"
        aria-pressed={compact}
        aria-label="Compact view"
        title={compact ? 'Show timeline' : 'Compact view'}
        onclick={() => (compact = !compact)}
      >
        {#if compact}<ListCollapse />{:else}<List />{/if}
      </Button>
    </div>
  </div>

  <div class="feed">
    {#each shown as row (row.tag)}
      {@const tag = encodeURIComponent(row.tag)}
      {@const url = repository + '/releases/tag/' + tag}
      <section id={row.tag} class:latest={row.tag === newest}>
        <div class="version">
          <h2><a href={'#' + tag}>{row.tag}</a></h2>
          <time datetime={row.date}>{dates.format(new Date(row.date))}</time>
        </div>
        <div class="track" aria-hidden="true"><span></span></div>
        <div class="entry">
          <div class="meta">
            <span class="category">{row.kind}</span>
            {#if row.tag === newest}<span class="text-xs font-medium text-signal">
                Latest release
              </span>{/if}
            <a class="source" href={url} aria-label={'View ' + row.tag + ' on GitHub'}>
              GitHub <ArrowUpRight class="size-3.5" aria-hidden="true" />
            </a>
          </div>
          {#if row.headline}<p class="headline">{row.headline}</p>{/if}
          {#if row.description.length}<div class="summary">
              <Markdown tokens={row.description} base={repository + '/blob/' + tag + '/'} />
            </div>{/if}
          {#if row.topics.length}
            <div class="tags">
              {#each row.topics.slice(0, 4) as name}
                <Button
                  variant={topic === name ? 'secondary' : 'outline'}
                  size="xs"
                  aria-pressed={topic === name}
                  onclick={() => (topic = topic === name ? '' : name)}
                >
                  {name}
                </Button>
              {/each}
            </div>
          {/if}
          {#if row.guide}
            {#key row.body}
              <ReleaseGuide guide={row.guide} tag={row.tag} base={repository + '/blob/' + tag + '/'} />
            {/key}
          {/if}
          {#if row.tokens.length}
            <details>
              <summary><ChevronDown class="size-4" aria-hidden="true" />Full release notes</summary>
              <div class="mt-4">
                <Markdown tokens={row.tokens} base={repository + '/blob/' + tag + '/'} />
              </div>
            </details>
          {:else}
            <a href={url} class="sub-link mt-2">
              View release on GitHub <ArrowUpRight aria-hidden="true" />
            </a>
          {/if}
        </div>
      </section>
    {:else}
      <div class="py-8 text-center text-sm text-muted-foreground">
        {#if !history.length}
          {loading
            ? 'Loading releases…'
            : failed
              ? 'Release history is unavailable.'
              : 'No published releases yet.'}
        {:else}
          <p class="mb-3" role="status">No matching releases.</p>
          <Button
            variant="outline"
            onclick={() => {
              topic = ''
              query = ''
            }}
          >
            Clear filters
          </Button>
        {/if}
      </div>
    {/each}
  </div>
</div>

<style>
  .timeline {
    border: 1px solid var(--border);
    border-radius: 0.9rem;
    overflow: hidden;
  }
  .toolbar {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    justify-content: space-between;
    gap: 1rem;
    padding: 1.1rem 1.65rem;
    border-bottom: 1px solid var(--border);
    background: color-mix(in srgb, var(--muted) 36%, var(--background));
  }
  .feed {
    padding: clamp(1.4rem, 3vw, 2.65rem) clamp(1rem, 4vw, 4rem);
  }
  section {
    scroll-margin-top: 6.5rem;
    display: grid;
    grid-template-columns: minmax(7rem, 14%) 4.4rem minmax(0, 1fr);
    overflow-wrap: anywhere;
  }
  .version {
    text-align: right;
  }
  h2 {
    font: 560 1rem/1.6 var(--font-mono);
    letter-spacing: -0.035em;
  }
  time {
    font-size: 0.875rem;
    color: var(--muted-foreground);
  }
  .track {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 0.65rem;
    padding-top: 0.41rem;
  }
  .track span {
    background: var(--background);
    border: 2px solid var(--muted-foreground);
    width: 0.76rem;
    height: 0.76rem;
    border-radius: 100%;
  }
  .latest .track span,
  section:target .track span {
    background: var(--signal);
    border-color: var(--signal);
    box-shadow: 0 0 0 5px color-mix(in srgb, var(--signal) 12%, transparent);
  }
  section:not(:last-child) .track::after {
    content: '';
    background: var(--border);
    width: 1px;
    flex: 1;
    margin-bottom: 0.42rem;
  }
  section:not(:last-child) .entry {
    padding-bottom: 2.5rem;
  }
  .meta,
  .tags,
  summary,
  .source {
    display: flex;
    align-items: center;
    gap: 0.5rem;
    flex-wrap: wrap;
  }
  .category {
    font-size: 0.78rem;
    font-weight: 520;
    border: 1px solid var(--border);
    background: var(--muted);
    padding: 0.14rem 0.7rem;
    border-radius: 2rem;
  }
  .latest .category {
    background: color-mix(in srgb, var(--signal) 7%, var(--background));
    border-color: color-mix(in srgb, var(--signal) 28%, var(--background));
    color: var(--signal);
  }
  .source {
    margin-left: auto;
    gap: 0.25rem;
    font-size: 0.82rem;
    color: var(--muted-foreground);
  }
  .headline {
    font-size: clamp(1.075rem, 1.7vw, 1.32rem);
    font-weight: 580;
    letter-spacing: -0.025em;
    line-height: 1.35;
    margin: 0.65rem 0 0.38rem;
    max-width: 63ch;
    text-wrap: pretty;
  }
  .summary {
    font-size: 1rem;
    color: var(--muted-foreground);
    line-height: 1.55;
    max-width: 78ch;
  }
  .summary :global(.markdown) {
    line-height: inherit;
  }
  .tags {
    margin-top: 0.95rem;
  }
  details {
    margin-top: 0.92rem;
  }
  summary {
    cursor: pointer;
    width: fit-content;
    font-size: 0.85rem;
    font-weight: 500;
    gap: 0.25rem;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  details[open] summary :global(svg) {
    transform: rotate(180deg);
  }
  a:hover,
  summary:hover,
  section:target h2 {
    color: var(--signal);
  }
  .compact .track,
  .compact .tags,
  .compact .summary,
  .compact .category,
  .compact .meta span {
    display: none;
  }
  .compact section {
    grid-template-columns: 9rem minmax(0, 1fr);
    gap: 1.75rem;
  }
  .compact .entry {
    padding-bottom: 0 !important;
  }
  .compact section + section {
    margin-top: 1.2rem;
    padding-top: 1.2rem;
    border-top: 1px solid var(--border);
  }
  .compact .headline {
    margin: 0;
    font-size: 1rem;
  }
  .compact .meta {
    float: right;
    margin-left: 1rem;
  }
  .compact details {
    margin-top: 0.4rem;
  }
  @media (prefers-reduced-motion: no-preference) {
    .latest .track span {
      animation: signal 1.7s ease-out;
    }
    @keyframes signal {
      0% {
        box-shadow: 0 0 0 0 color-mix(in srgb, var(--signal) 48%, transparent);
      }
      75% {
        box-shadow: 0 0 0 13px transparent;
      }
    }
  }
  @media (max-width: 850px) {
    .toolbar {
      padding: 1rem;
    }
    .filters {
      width: 100%;
      flex-wrap: wrap;
    }
    section,
    .compact section {
      grid-template-columns: 1.6rem minmax(0, 1fr);
      gap: 0;
    }
    .version {
      display: flex;
      gap: 0.65rem;
      align-items: baseline;
      flex-wrap: wrap;
      text-align: left;
      grid-column: 2;
      margin-bottom: 0.55rem;
    }
    .entry {
      grid-column: 2;
      min-width: 0;
    }
    .track {
      grid-column: 1;
      grid-row: 1 / 3;
      align-items: flex-start;
    }
    section:not(:last-child) .track::after {
      margin-left: 0.35rem;
    }
    .compact section {
      grid-template-columns: 0 minmax(0, 1fr);
    }
  }
  @media (max-width: 520px) {
    .filters > div:first-child {
      flex-basis: 100%;
    }
    .filters :global(button:last-child) {
      margin-left: auto;
    }
    .meta span:not(.category) {
      display: none;
    }
  }
</style>
