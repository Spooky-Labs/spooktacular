<script lang="ts">
  import { ArrowUpRight } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import { repository } from './links'
  import { title, notice, terms } from './license'
</script>

<article class="shell section-pad">
  <div class="mx-auto max-w-3xl">
    <p class="eyebrow">Spooktacular</p>
    <h1 class="page-heading">{title}</h1>
    <p class="mt-5 text-muted-foreground">{notice}</p>
    <div class="my-8 flex flex-col gap-6 border-y py-8 leading-7">
      {#each terms as paragraph}
        <p>{paragraph}</p>
      {/each}
    </div>
    <p class="mb-6 leading-relaxed">
      This license covers the public Spooktacular repository. The Server image includes its license and dependency notices. This page does not grant redistribution rights for Desktop.
    </p>
    <Button href={repository + '/blob/main/LICENSE'} variant="outline">
      View license on GitHub <ArrowUpRight data-icon="inline-end" />
    </Button>
  </div>
</article>
