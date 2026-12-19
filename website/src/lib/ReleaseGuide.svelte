<script lang="ts">
  import { onMount } from 'svelte'
  import { ChevronDown, Circle, CircleCheck, ClipboardCheck, RotateCcw } from '@lucide/svelte'
  import { Button } from './components/ui/button'
  import Markdown from './Markdown.svelte'
  import type { highlights } from './highlights'

  let {
    guide,
    base,
    tag,
  }: {
    guide: NonNullable<ReturnType<typeof highlights>['guide']>
    base: string
    tag: string
  } = $props()
  let interactive = $state(false)
  let checked = $state<number[]>([])
  onMount(() => {
    interactive = true
  })
</script>

<details class="guide">
  <summary>
    <ClipboardCheck class="size-4" aria-hidden="true" />
    Test this release
    <span class="count">{guide.checks.length} checks</span>
    <ChevronDown class="chevron size-4" aria-hidden="true" />
  </summary>
  <div class="body">
    <h3>Setup and prerequisites</h3>
    <Markdown tokens={guide.setup} {base} />
    <div class="progress">
      <h3>Testing focus areas</h3>
      {#if interactive}
        <span role="status">{checked.length} of {guide.checks.length} tried</span>
        <Button
          variant="ghost"
          size="icon-sm"
          aria-label="Reset checks for {tag}"
          disabled={!checked.length}
          onclick={() => (checked = [])}
        >
          <RotateCcw />
        </Button>
      {/if}
    </div>
    {#if interactive}
      <p class="hint">Mark each check as you try it. Progress resets on reload. Nothing is sent.</p>
    {/if}
    <ol>
      {#each guide.checks as [scenario, action, expected], i}
        {@const done = checked.includes(i)}
        <li class:done>
          <div class="title">
            {#if interactive}
              <Button
                variant="ghost"
                size="icon-sm"
                aria-label={'Tried ' + scenario.text}
                aria-pressed={done}
                onclick={() => (checked = done ? checked.filter((n) => n !== i) : [...checked, i])}
              >
                {#if done}<CircleCheck />{:else}<Circle />{/if}
              </Button>
            {/if}
            <span class="index">{String(i + 1).padStart(2, '0')}</span>
            <h4>{scenario.text}</h4>
          </div>
          <div class="instruction">
            <Markdown
              tokens={[...action.tokens, { type: 'text', raw: ' ', text: ' ' }, ...expected.tokens]}
              {base}
            />
          </div>
        </li>
      {/each}
    </ol>
    <Markdown tokens={guide.more} {base} />
    <h3>Known issues</h3>
    <Markdown tokens={guide.issues} {base} />
    <h3>How to report feedback</h3>
    <Markdown tokens={guide.feedback} {base} />
  </div>
</details>

<style>
  .guide {
    margin-top: 1.1rem;
    border: 1px solid var(--border);
    border-radius: var(--radius);
    background: color-mix(in srgb, var(--muted) 25%, var(--background));
  }
  summary,
  .title,
  .progress {
    display: flex;
    align-items: center;
    gap: 0.55rem;
  }
  summary {
    cursor: pointer;
    padding: 0.8rem 1rem;
    font-size: 0.9rem;
    font-weight: 550;
    flex-wrap: wrap;
  }
  summary::-webkit-details-marker {
    display: none;
  }
  summary:hover,
  summary :global(svg:first-child),
  .done .index {
    color: var(--signal);
  }
  .count,
  .progress span,
  .hint {
    font-size: 0.8rem;
    color: var(--muted-foreground);
    font-weight: 450;
  }
  .count,
  .progress span {
    margin-left: auto;
  }
  .guide[open] summary :global(.chevron) {
    transform: rotate(180deg);
  }
  .body {
    padding: clamp(0.85rem, 2.5vw, 1.5rem);
    border-top: 1px solid var(--border);
    background: var(--background);
    border-radius: 0 0 var(--radius) var(--radius);
    font-size: 0.93rem;
  }
  .body > h3:not(:first-child),
  .progress {
    margin-top: 1.65rem;
  }
  h3,
  h4 {
    font-weight: 580;
    letter-spacing: -0.02em;
  }
  h3 {
    font-size: 1.08rem;
    margin-bottom: 0.55rem;
  }
  .progress {
    flex-wrap: wrap;
  }
  .progress h3 {
    margin: 0;
  }
  .hint {
    margin-top: 0.25rem;
  }
  ol {
    margin: 0.9rem 0;
    border-block: 1px solid var(--border);
  }
  li {
    padding-block: 1.05rem;
  }
  li + li {
    border-top: 1px solid var(--border);
  }
  .index {
    font: 500 0.8rem var(--font-mono);
    color: var(--muted-foreground);
  }
  .instruction {
    margin-top: 0.4rem;
    max-width: 76ch;
    text-wrap: pretty;
  }
  .body :global(.markdown) {
    line-height: 1.6;
  }
  @media (max-width: 580px) {
    .progress h3 {
      flex-basis: 100%;
    }
    .progress span {
      margin-left: 0;
    }
    .progress {
      row-gap: 0.15rem;
    }
  }
</style>
