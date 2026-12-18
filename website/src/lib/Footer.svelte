<script lang="ts">
  import { home, features, downloads, docs, guides, installation, repository } from './links'
  import { copyright, title } from './license'
  import { license, roadmap, changelog } from './links'
  const groups = [
    {
      name: 'Spooktacular',
      links: [
        ['Features', features],
        ['Try the CLI', features + '#demo'],
        ['Downloads', downloads],
        ['Roadmap', roadmap],
        ['Changelog', changelog],
      ],
    },
    {
      name: 'Documentation',
      links: [
        ['Installation', installation],
        ['First virtual Mac', guides + 'gettingstarted/'],
        ['Command reference', guides + 'commands/'],
        ['All docs', docs],
      ],
    },
    {
      name: 'Community',
      links: [
        ['GitHub', repository],
        ['Discussions', repository + '/discussions'],
        ['Support', repository + '/blob/main/SUPPORT.md'],
        ['Security', repository + '/security/policy'],
        ['OpenSSF Best Practices ↗', 'https://www.bestpractices.dev/en/projects/18280'],
      ],
    },
  ]
</script>

<footer class="border-t bg-muted/20">
  <div class="shell">
    <div class="grid gap-10 py-12 lg:grid-cols-[1fr_2fr] lg:py-16">
      <div>
        <a
          href={home}
          class="inline-flex items-center gap-2 text-xl font-semibold tracking-[-.045em]"
        >
          <img class="ghost" src={home + 'ghost.png'} alt="" width="32" height="32" />Spooktacular
        </a>
        <p class="mt-2 text-sm text-muted-foreground">
          An open source project from
          <a
            class="underline underline-offset-4 hover:text-foreground"
            href="https://spookylabs.ai/"
          >
            SpookyLabs.ai
          </a>
        </p>
      </div>
      <nav
        aria-label="Footer"
        class="grid grid-cols-2 gap-x-3 gap-y-8 text-sm sm:grid-cols-3 sm:gap-8"
      >
        {#each groups as group}
          <div class="flex flex-col items-start gap-3">
            <h2 class="mb-1 font-semibold">{group.name}</h2>
            {#each group.links as [label, href]}
              <a {href} class="text-muted-foreground hover:text-foreground">{label}</a>
            {/each}
          </div>
        {/each}
      </nav>
    </div>
    <div
      class="flex flex-wrap items-center justify-between gap-4 border-t py-6 text-xs text-muted-foreground"
    >
      <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
        <span>{copyright}</span>
        <a class="underline underline-offset-4 hover:text-foreground" href={license}>{title}</a>
      </div>
      <span>Made with 🌲🌲🌲 in Cascadia</span>
    </div>
  </div>
</footer>
