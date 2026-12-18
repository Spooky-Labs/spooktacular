# Spooktacular website

The homepage, Features, Downloads, Roadmap, Changelog and License are prerendered with Svelte 5 and hydrated in the browser. The same site renders DocC guides, tutorials and Swift symbols to HTML at build time. The static build includes the recipe schema, public Markdown guides, the domain file, and the agent index. It uses the neutral shadcn-svelte components in `src/lib/components/ui`. The ghost comes from the project's existing brand kit. Green marks status, connections, and focus.

## Project updates

Edit [ROADMAP.md](../ROADMAP.md) on `main` to update [Roadmap](https://spooktacular.io/roadmap/). Publish or edit [GitHub Releases](https://github.com/Spooky-Labs/spooktacular/releases) to update [Changelog](https://spooktacular.io/changelog/). Published pre-releases are labeled. Drafts stay private. When the GitHub release title is just a version, the timeline uses the first sentence of the notes as the headline. Keep that sentence short. The version number determines the release type. Topic filters match terms in the highlights before the standard installation instructions.

Each page refreshes its content directly from the public GitHub API when opened. The static HTML includes the repository content available at build time for search engines, readers without JavaScript and GitHub outages. The site renders Markdown as text and elements and ignores embedded HTML. There’s no separate website copy to maintain.

Keep roadmap diagrams in top-level `mermaid` fences in `ROADMAP.md`. Use plain `flowchart` syntax with `accTitle` and `accDescr`. Each diagram becomes a tab. The heading before the fence provides its title and the link to its checklist. To make an overview branch selectable, match its subgraph ID to the lowercase `accTitle` of the detail diagram. The build renders SVG with Mermaid’s base theme. The site supplies the colors, type and motion so GitHub can use its own theme. If a flowchart changes after deployment, the page loads the flowchart renderer on demand.

## Preview

From `website/` use Node 26 LTS, Ruby 3.3, and the project's Xcode 27 and SwiftPM toolchain on an Apple Silicon Mac. Build once before running checks so the generated repository metadata and documentation are present.

```sh
npm ci
npm run build
npm run check
npm run preview -- --host 127.0.0.1 --port 4178
```

Open [the local preview](http://127.0.0.1:4178/). Use `npm run dev` for live editing. Swift comments and the [DocC catalog](../Documentation/) supply the documentation. Run the build again after editing them. The generated site, Swift documentation output, and local preview files are ignored by Git.

## Documentation and artwork

`scripts/handbook.mjs` turns DocC render nodes into linked HTML. `Docs.svelte` renders the chapter navigation and article. Reading, following links and opening tutorial answers work without JavaScript. Only the header hydrates. Search loads its index on first use. The full DocC archive remains available for Xcode.

`Machines.svelte` draws the physical Mac mini in aluminum and each guest as a wireframe with the Spooky Labs ghost. `Topology.svelte` uses the simulated guest state. `Scene.svelte` illustrates individual operations as they scroll into view. Keep the last frame meaningful with animation disabled. To refresh the README animations after changing the shared artwork, run `npm run build`, `npx playwright install chromium` and `npm run illustrations`. Commit the exported SVGs in `docs/assets/`. They include the ghost, styles and motion preferences and need no external resources.

## Interaction model

- The header reads the public star count and latest stable release from the GitHub REST API. It revalidates on page load and when a visitor returns to a visible tab after a minute. It respects rate limits and keeps the last known star count during outages. The build also checks the release for an uploaded Apple Silicon package and its matching checksum. The download button, release notes and checksum use one version. If the live lookup fails the build snapshot stays available. Offline builds reuse the last validated release. A clean checkout falls back to the verified GitHub metadata in `scripts/verified-release.json`. Refresh that file after checking the package signature and checksum for a new release.
- The homepage diagram and the CLI on Features share the state of the two sample guests through session storage. Paused guests still occupy a macOS slot. Try `help` to list demo commands. Use Reset to start over. The site never saves typed commands or sends them to a server.
- The homepage walkthrough is a replayable simulation. It lists guests, checks their OS versions and runs a sample Swift test command. With reduced motion enabled the controls advance one step at a time. The static page includes the full transcript.
- The [shadcn-svelte theme toggle](https://www.shadcn-svelte.com/docs/dark-mode/svelte#add-a-mode-toggle) follows the device preference until the first click. The browser remembers an explicit light or dark choice across pages.

## Link previews and indexing

The page metadata, sitemap and crawler directives use `https://spooktacular.io/` as the public origin. The tutorial chapter alias points to its course. Swift symbols use their enclosing type in page titles.

After changing the artwork or preview headlines in `src/lib/social.mjs`, run `npm run build`, `npx playwright install chromium`, `npm run previews` and `npm run build` again. Commit the new PNGs in `static/og/`. The generator uses local fonts and diagrams and runs offline. The published HTML contains the metadata before any scripts run.

## Verify

```sh
npx playwright install chromium webkit
npx playwright test --browser chromium
npx playwright test --browser webkit
```

These checks exercise the static build with fixture GitHub responses, keyboard and touch input, a test clipboard, replay controls, versioned installer links, and local DocC navigation. They do not install Spooktacular or launch a VM.

## Press kit

The [press page](https://spooktacular.io/press/) and its downloads use the original ghost and outlined Geist SemiBold lettering in `scripts/brand/`. The square mark belongs to Spooktacular. Keep the company ghost unboxed. Edit the descriptions and colors in `src/lib/press.mjs`.

After a local production build at the root path, use `npm run press` with Playwright Chromium, Poppler, FFmpeg with libx264 and zip installed. The script captures the local homepage without external requests, exports the hero at 30 fps, prints the brand guide and bundles the assets. Run `npm run previews` to refresh the social cards, then `npm run build` to include all the new files. Review the exports in `static/press-kit/` and commit them alongside their sources. Regular builds use the checked-in files.

## Hosting

Serve the contents of `website/build/` at the web root, including `.nojekyll`, `CNAME`, and `docs/`. Use directory indexes. Deep links map to generated HTML files. To preview under a prefix, set `BASE_PATH=/spooktacular` consistently for build, preview, and tests.

[Website CI](../.github/workflows/pages.yml) builds the Svelte pages and Swift-DocC catalog together. Pull requests run the site checks without deployment permissions. After a merge to main, the deploy job publishes the checked artifact at https://spooktacular.io/. Use the workflow’s manual run on main to republish. The MIT license page and copyright notices come from the root LICENSE file.
