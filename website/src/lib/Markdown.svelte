<script lang="ts">
  import Diagram from './Diagram.svelte'
  import type { Token, Tokens } from 'marked'
  import { Circle, CircleCheck } from '@lucide/svelte'

  let { tokens, base }: { tokens: Token[]; base: string } = $props()

  // GitHub Markdown can contain arbitrary HTML. Render known tokens as elements
  // and let Svelte escape text. Never load remote images or embed HTML.
  function destination(href: string) {
    try {
      if (href.startsWith('#')) return href
      const link = new URL(href, base)
      if (link.protocol === 'https:' && !link.username && !link.password) return link.href
    } catch {
      // Keep the link label when a URL isn't usable.
    }
  }
</script>

{#snippet items(list: Tokens.ListItem[])}
  {#each list as item}
    <li class:task={item.task}>{@render render(item.tokens)}</li>
  {/each}
{/snippet}

{#snippet render(nodes: Token[] | undefined)}
  {#each nodes ?? [] as node}
    {#if node.type === 'paragraph'}
      <p>{@render render(node.tokens)}</p>
    {:else if node.type === 'heading'}
      <h3>{@render render(node.tokens)}</h3>
    {:else if node.type === 'checkbox'}
      {#if node.checked}
        <CircleCheck class="size-4 text-signal" aria-hidden="true" /><span class="sr-only">
          Completed.
        </span>
      {:else}
        <Circle class="size-4 text-muted-foreground" aria-hidden="true" /><span class="sr-only">
          Open.
        </span>
      {/if}
    {:else if node.type === 'list'}
      {#if node.ordered}
        <ol start={node.start || 1}>{@render items(node.items)}</ol>
      {:else}
        <ul>{@render items(node.items)}</ul>
      {/if}
    {:else if node.type === 'link'}
      {@const href = destination(node.href)}
      {#if href}<a {href}>{@render render(node.tokens)}</a>{:else}{@render render(node.tokens)}{/if}
    {:else if node.type === 'strong'}
      <strong>{@render render(node.tokens)}</strong>
    {:else if node.type === 'em'}
      <em>{@render render(node.tokens)}</em>
    {:else if node.type === 'del'}
      <del>{@render render(node.tokens)}</del>
    {:else if node.type === 'blockquote'}
      <blockquote>{@render render(node.tokens)}</blockquote>
    {:else if node.type === 'roadmapFlow'}
      <Diagram source={node.text} index={node.index} />
    {:else if node.type === 'code'}
      <pre><code>{node.text}</code></pre>
    {:else if node.type === 'codespan'}
      <code>{node.text}</code>
    {:else if node.type === 'br'}
      <br />
    {:else if node.type === 'hr'}
      <hr />
    {:else if node.type === 'text' && node.tokens}
      {@render render(node.tokens)}
    {:else if node.type === 'text' || node.type === 'escape' || node.type === 'image'}
      {node.text}
    {:else if node.type === 'table'}
      <div class="overflow-x-auto">
        <table>
          <thead>
            <tr>
              {#each node.header as cell}<th>{@render render(cell.tokens)}</th>{/each}
            </tr>
          </thead>
          <tbody>
            {#each node.rows as row}<tr>
                {#each row as cell}<td>{@render render(cell.tokens)}</td>{/each}
              </tr>{/each}
          </tbody>
        </table>
      </div>
    {/if}
  {/each}
{/snippet}

<div class="markdown">{@render render(tokens)}</div>

<style>
  .markdown {
    color: var(--muted-foreground);
    overflow-wrap: anywhere;
    line-height: 1.74;
  }
  .markdown > :global(* + *) {
    margin-top: 1rem;
  }
  h3 {
    margin-top: 1.65rem;
    color: var(--foreground);
    font-size: 1.13rem;
    font-weight: 580;
    letter-spacing: -0.022em;
  }
  a {
    color: var(--foreground);
    text-decoration: underline;
    text-underline-offset: 0.22em;
    text-decoration-color: var(--muted-foreground);
  }
  a:hover {
    color: var(--signal);
  }
  strong {
    color: var(--foreground);
    font-weight: 580;
  }
  code {
    font-size: 0.88em;
    color: var(--foreground);
    background: var(--muted);
    border-radius: 4px;
    padding: 0.1em 0.28em;
  }
  pre {
    background: var(--muted);
    overflow-x: auto;
    border: 1px solid var(--border);
    padding: 1rem;
    border-radius: var(--radius);
    line-height: 1.55;
  }
  pre code {
    padding: 0;
  }
  li {
    position: relative;
    margin-block: 0.7rem;
    margin-left: 1.55rem;
    list-style: disc;
  }
  ol > li {
    list-style: decimal;
  }
  .task {
    list-style: none;
  }
  .task :global(svg) {
    position: absolute;
    left: -1.55rem;
    top: 0.35rem;
  }
  blockquote {
    padding-left: 1em;
    border-left: 2px solid var(--border);
  }
  th,
  td {
    text-align: left;
    padding: 0.5rem;
    border-bottom: 1px solid var(--border);
  }
</style>
