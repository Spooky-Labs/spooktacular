<script lang="ts">
  import { onMount } from 'svelte'
  import { marked, type Token } from 'marked'
  import { ArrowUpRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository } from './links'
  import { roadmap, releases } from './project.mjs'
  import initialRoadmap from './generated/roadmap.md?raw'
  import initialReleases from './generated/releases.json'
  import Markdown from './Markdown.svelte'
  import Study from './Study.svelte'
  import Diagram from './Diagram.svelte'

  let { page }: { page: 'roadmap' | 'changelog' } = $props()
  const plan = $derived(page === 'roadmap')
  const title = $derived(plan ? 'Roadmap' : 'Changelog')
  const source = $derived(repository + (plan ? '/blob/main/ROADMAP.md' : '/releases'))
  const base = repository + '/blob/main/'
  const dates = new Intl.DateTimeFormat('en-US', { dateStyle: 'long', timeZone: 'UTC' })
  let documentText = $state.raw(initialRoadmap)
  let history = $state.raw<Awaited<ReturnType<typeof releases>>>(initialReleases)
  let failed = $state(false)
  let loading = $state(false)
  const controller = new AbortController()

  async function refresh() {
    loading = true
    try {
      const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(10000)])
      if (plan) documentText = await roadmap(signal)
      else history = await releases(signal)
      failed = false
    } catch {
      failed = !controller.signal.aborted
    } finally {
      loading = false
    }
  }

  onMount(() => {
    void refresh()
    return () => controller.abort()
  })

  function slug(text: string) {
    return text
      .toLowerCase()
      .replace(/[^\p{L}\p{N} -]/gu, '')
      .trim()
      .replace(/\s+/g, '-')
  }

  const outline = $derived.by(() => {
    const intro: Token[] = []
    const sections: { id: string; heading: string; tokens: Token[] }[] = []
    let tokens = intro
    const maps: { source: string; heading: string; id: string; checks: number }[] = []
    let heading = ''
    let id = ''
    for (const token of marked.lexer(documentText)) {
      if (token.type === 'heading' && token.depth === 1 && !sections.length) continue
      if (token.type === 'heading' && token.depth === 2) {
        heading = token.text
        const key = slug(heading) || 'section'
        id = key
        for (let i = 1; sections.some((section) => section.id === id); i++) id = key + '-' + i
        tokens = []
        sections.push({ id, heading, tokens })
      } else if (token.type === 'code' && token.lang === 'mermaid') {
        maps.push({ source: token.text, heading, id, checks: 0 })
      } else if (token.type === 'heading' && token.depth === 3) {
        heading = token.text
        id = slug(heading)
        tokens.push({ ...token, anchor: id })
      } else if (token.type === 'list' && maps.length && maps.at(-1)?.id === id) {
        maps[maps.length - 1].checks += token.items.filter(
          (item: { task: boolean }) => item.task,
        ).length
        tokens.push(token)
      } else tokens.push(token)
    }
    return { intro, sections, maps }
  })

  function notes(body: string) {
    const tokens = marked.lexer(body).filter((t) => t.type !== 'space' && t.type !== 'html')
    const first = tokens[0]
    if (
      first?.type === 'heading' &&
      /^Spooktacular( v?[\d.]+)? for Apple Silicon$/i.test(first.text)
    )
      tokens.shift()
    const split = tokens.findIndex((t) => t.type === 'heading')
    return split === -1
      ? { summary: tokens, rest: [] }
      : { summary: tokens.slice(0, split), rest: tokens.slice(split) }
  }
</script>

<article class="shell pb-20">
  <header class="flex flex-wrap items-center justify-between gap-6 py-10 sm:py-12">
    <div>
      <p class="eyebrow">Spooktacular</p>
      <h1 class="page-heading">{title}<span class="text-signal">.</span></h1>
      {#if !plan}<div class="mt-6">
          <Button variant="outline" size="sm" href={source}>
            GitHub Releases
            <ArrowUpRight data-icon="inline-end" />
          </Button>
        </div>{/if}
    </div>
    {#if plan}
      <Button href={source} size="sm" variant="outline">
        ROADMAP.md <ArrowUpRight data-icon="inline-end" />
      </Button>
    {:else}
      <div class="hidden w-1/3 max-w-80 sm:block"><Study name="stack" {title} /></div>
    {/if}
  </header>
  {#if failed}
    <div role="status" class="mb-6 flex flex-wrap items-center gap-3 text-sm text-muted-foreground">
      Couldn’t refresh from GitHub.{plan || history.length ? ' Showing the last site build.' : ''}
      <Button variant="outline" size="sm" onclick={refresh} disabled={loading}>
        {loading ? 'Refreshing…' : 'Retry'}
      </Button>
    </div>
  {/if}
  {#if plan && outline.maps.length}
    <Diagram maps={outline.maps} />
  {/if}
  <div
    class="grid items-start gap-x-16 border-t pt-10 lg:grid-cols-[15rem_minmax(0,1fr)] xl:gap-x-24"
  >
    <nav
      aria-label={title + ' sections'}
      class="sticky top-24 hidden max-h-[calc(100dvh-8rem)] overflow-auto lg:block"
    >
      <p class="mb-4 text-sm font-medium">{plan ? 'On this page' : 'Versions'}</p>
      <ul class="grid gap-3 text-sm text-muted-foreground">
        {#if plan}
          {#each outline.sections as section}
            <li><a class="hover:text-foreground" href={'#' + section.id}>{section.heading}</a></li>
          {/each}
        {:else}
          {#each history as entry}
            <li>
              <a class="font-mono hover:text-foreground" href={'#' + encodeURIComponent(entry.tag)}>
                {entry.tag}
              </a>
            </li>
          {/each}
        {/if}
      </ul>
    </nav>
    <div class="min-w-0 max-w-[48rem]">
      {#if plan}
        <Markdown tokens={outline.intro} {base} />
        {#each outline.sections as section (section.id)}
          <section id={section.id}>
            <h2>{section.heading}</h2>
            <Markdown tokens={section.tokens} {base} />
          </section>
        {/each}
      {:else}
        {#each history as entry (entry.tag)}
          {@const content = notes(entry.body)}
          {@const tag = encodeURIComponent(entry.tag)}
          {@const releaseBase = repository + '/blob/' + tag + '/'}
          <section id={entry.tag}>
            <div class="mb-5 flex flex-wrap items-center justify-between gap-2">
              <h2>
                <a
                  class="inline-flex items-center gap-2 hover:text-signal"
                  href={repository + '/releases/tag/' + tag}
                >
                  {entry.tag}
                  <ArrowUpRight class="size-5" aria-hidden="true" />
                </a>
              </h2>
              <time class="text-sm text-muted-foreground" datetime={entry.date}>
                {dates.format(new Date(entry.date))}
              </time>
            </div>
            {#if entry.prerelease}<p class="eyebrow">Pre-release</p>{/if}
            {#if entry.name && ![entry.tag, 'Spooktacular ' + entry.tag].includes(entry.name)}
              <p class="mb-3 text-lg font-medium">{entry.name}</p>
            {/if}
            <Markdown tokens={content.summary} base={releaseBase} />
            {#if content.rest.length}
              <details class="mt-5">
                <summary class="w-fit cursor-pointer text-sm font-medium hover:text-signal">
                  Full release notes
                </summary>
                <Markdown tokens={content.rest} base={releaseBase} />
              </details>
            {:else if !content.summary.length}
              <a href={repository + '/releases/tag/' + tag} class="underline underline-offset-4">
                View release on GitHub
              </a>
            {/if}
          </section>
        {:else}
          {#if !failed}<p role="status">
              {loading ? 'Loading releases…' : 'No releases to display.'}
            </p>{/if}
        {/each}
      {/if}
    </div>
  </div>
</article>

<style>
  section {
    scroll-margin-top: 6.5rem;
    overflow-wrap: anywhere;
  }
  section:not(:first-child) {
    margin-top: 2.5rem;
    padding-top: 2.5rem;
    border-top: 1px solid var(--border);
  }
  h2 {
    font-size: clamp(1.4rem, 3vw, 1.85rem);
    font-weight: 600;
    letter-spacing: -0.035em;
    line-height: 1.18;
  }
  section > h2 {
    margin-bottom: 1.25rem;
  }
</style>
