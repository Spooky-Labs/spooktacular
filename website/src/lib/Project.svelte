<script lang="ts">
  import { onMount } from 'svelte'
  import { marked, type Token } from 'marked'
  import { ArrowUpRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository, guides } from './links'
  import { roadmap, releases } from './project.mjs'
  import initialRoadmap from './generated/roadmap.md?raw'
  import initialReleases from './generated/releases.json'
  import Markdown from './Markdown.svelte'
  import Study from './Study.svelte'
  import Timeline from './Timeline.svelte'
  import Diagram from './Diagram.svelte'

  let { page }: { page: 'roadmap' | 'changelog' } = $props()
  const plan = $derived(page === 'roadmap')
  const title = $derived(plan ? 'Roadmap' : 'Changelog')
  const source = $derived(repository + (plan ? '/blob/main/ROADMAP.md' : '/releases'))
  const base = repository + '/blob/main/'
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
  <p class="mb-7 max-w-3xl text-muted-foreground leading-relaxed">
    {plan
      ? 'The roadmap tracks work on the public Mac package.'
      : 'These release notes cover the Mac installer, CLI, host service and Desktop betas.'}
    For compatible versions, see
    <a class="underline" href={guides + 'server/'}>Server setup</a>
    and <a class="underline" href={guides + 'desktop/'}>Desktop setup</a>.
  </p>
  {#if failed}
    <div role="status" class="mb-6 flex flex-wrap items-center gap-3 text-sm text-muted-foreground">
      Couldn’t refresh from GitHub.{plan || history.length ? ' Showing the last site build.' : ''}
      <Button variant="outline" size="sm" onclick={refresh} disabled={loading}>
        {loading ? 'Refreshing…' : 'Retry'}
      </Button>
    </div>
  {/if}
  {#if !plan}
    <Timeline {history} {loading} {failed} />
  {:else}
    {#if outline.maps.length}
      <Diagram maps={outline.maps} />
    {/if}
    <div
      class="grid items-start gap-x-16 border-t pt-10 lg:grid-cols-[15rem_minmax(0,1fr)] xl:gap-x-24"
    >
      <nav
        aria-label={title + ' sections'}
        class="sticky top-24 hidden max-h-[calc(100dvh-8rem)] overflow-auto lg:block"
      >
        <p class="mb-4 text-sm font-medium">On this page</p>
        <ul class="grid gap-3 text-sm text-muted-foreground">
          {#each outline.sections as section}
            <li><a class="hover:text-foreground" href={'#' + section.id}>{section.heading}</a></li>
          {/each}
        </ul>
      </nav>
      <div class="min-w-0 max-w-[48rem]">
        <Markdown tokens={outline.intro} {base} />
        {#each outline.sections as section (section.id)}
          <section id={section.id}>
            <h2>{section.heading}</h2>
            <Markdown tokens={section.tokens} {base} />
          </section>
        {/each}
      </div>
    </div>
  {/if}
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
