# 🎨 Spooktacular website

![The site’s two wireframe Macs share a physical Apple Silicon host.](../Documentation/Assets/banner.svg)

The homepage, Features, Downloads, Roadmap, Changelog and License are prerendered with Svelte 5 and hydrated in the browser. The same site renders Markdown guides and tutorials to HTML at build time. The static build includes public Markdown guides, the domain file, and the agent index. It uses the neutral shadcn-svelte components in `src/lib/components/ui`. The ghost comes from the project's existing brand kit. Green marks status, connections, and focus.

## Product pages

The [Server](https://spooktacular.io/server/) and [Desktop](https://spooktacular.io/desktop/) pages use the shared Product view. Placement and Inventory are local examples. They never contact a live server. Keep release compatibility in the [setup guide](../Documentation/Guides/Server.md). Update the verified Linux tag and multi-platform digest in `src/lib/companions.ts` and the guide together. Check anonymous pulls before changing either.

Downloads and Desktop share one validated disk image. Publish the signed, stapled DMG and matching checksum as a Desktop prerelease tagged `desktop-vX.Y.Z-beta.N`. Leave GitHub’s latest stable release pointing to the CLI. Dispatch Website on main after publishing. The build reads the newest published Desktop beta and checks the exact tag, asset names, digest and URLs. It excludes drafts, source archives and temporary files.

## Project updates

Edit [ROADMAP.md](../ROADMAP.md) on `main` to update [Roadmap](https://spooktacular.io/roadmap/). Publish or edit [GitHub Releases](https://github.com/Spooky-Labs/spooktacular/releases) to update [Changelog](https://spooktacular.io/changelog/). Published pre-releases are labeled. Drafts stay private. When the GitHub release title is just a version, the timeline uses the first sentence of the notes as the headline. Keep that sentence short. The version number determines the release type. Topic filters match terms in the highlights before the standard installation instructions.

Each page refreshes its content directly from the public GitHub API when opened. The static HTML includes the repository content available at build time for search engines, readers without JavaScript and GitHub outages. The site renders Markdown as text and elements and ignores embedded HTML. There’s no separate website copy to maintain.

Keep roadmap diagrams in top-level `mermaid` fences in `ROADMAP.md`. Use plain `flowchart` syntax with `accTitle` and `accDescr`. Each diagram becomes a tab. The heading before the fence provides its title and the link to its checklist. To make an overview branch selectable, match its subgraph ID to the lowercase `accTitle` of the detail diagram. The build renders SVG with Mermaid’s base theme. The site supplies the colors, type and motion so GitHub can use its own theme. If a flowchart changes after deployment, the page loads the flowchart renderer on demand.

## Preview

From `website/` use Node.js 26 on Linux or macOS. Build once before running checks so the generated repository metadata and documentation are present.

```sh
npm ci
npm run build
npm run check
npm run preview -- --host 127.0.0.1 --port 4178
```

Open [the local preview](http://127.0.0.1:4178/). Use `npm run dev` for live editing. Restart the dev server after editing [handbook Markdown](../Documentation/README.md) or generated command help. Run the production build again before testing.

## Documentation and artwork

`scripts/handbook.mjs` renders [handbook chapters](../Documentation/README.md) to static HTML and appends the checked-in CLI help to the command reference. `Docs.svelte` renders the chapter navigation and article. Reading, following links and opening tutorial answers work without JavaScript. Only the header hydrates. Search loads its index on first use. The production build writes tiny HTML redirects for old Swift bookmarks listed in `scripts/symbol-links.json`. These point to the migration, operations and implementation guides and stay out of search and the sitemap.

`Machines.svelte` draws the physical Mac mini in aluminum and each guest as a wireframe with the Spooky Labs ghost. `Topology.svelte` animates the two guest slots. `Scene.svelte` illustrates individual operations as they scroll into view. Keep the last frame meaningful with animation disabled. To refresh the README animations after changing the shared artwork, run `npm run build`, `npx playwright install chromium` and `npm run illustrations`. Commit the exported SVGs in `Documentation/Assets/`. The SVGs embed the ghost, styles and motion preferences and need no external resources.

### GitHub illustrations

The small GitHub graphics share the [pixel ghost](scripts/brand/ghost.svg) and the site’s green accent. Edit [the scene definitions](scripts/brand/community.mjs) and run `node scripts/brand/community.mjs` from this directory. Commit the generated SVGs under `.github/art/`. The full `npm run illustrations` export includes these scenes too.

Use a relative image path in repository Markdown. Issue and discussion forms use absolute image URLs on `main` so the artwork resolves outside the repository file viewer. Use empty alt text for decoration. Keep instructions in text and inspect the final frame in light, dark and reduced-motion modes.

## Interaction model

- GitHub’s [latest stable release](https://docs.github.com/en/rest/releases/releases#get-the-latest-release) supplies the package, checksum, version and notes. A successful release explicitly [dispatches](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow) the website workflow on main for static readers. The browser revalidates on load and on returning to a visible tab after a minute. A missing, mismatched or unreachable release sends readers to GitHub’s latest release page. There is no installer version to update in the site source.
- The home page slider previews zero, one or two macOS VMs. Use the guest names to edit the example DHCP reservations and sparse disk capacities. The browser keeps those values in memory until reload. The daemon chooses real addresses automatically.
- The [shadcn-svelte theme toggle](https://www.shadcn-svelte.com/docs/dark-mode/svelte#add-a-mode-toggle) follows the device preference until the first click. The browser remembers an explicit light or dark choice across pages.

## Link previews and indexing

The page metadata, sitemap and crawler directives use `https://spooktacular.io/` as the public origin. The tutorial chapter alias points to its course. Each guide has its own title and canonical URL. The preview cards appear when someone shares a link in a chat or feed. They require no social account.

After changing the artwork or preview headlines in `src/lib/link-previews.mjs`, run `npm run build`, `npx playwright install chromium`, `npm run previews` and `npm run build` again. Commit the new PNGs in `static/og/`. The generator uses local fonts and diagrams and runs offline. The published HTML contains the metadata before any scripts run.

## Verify

```sh
npx playwright install chromium webkit
npx playwright test --browser chromium
npx playwright test --browser webkit
```

These checks exercise the static build with fixture GitHub responses, keyboard and touch input, a test clipboard, the VM layout controls, versioned installer links, and local handbook navigation. They do not install Spooktacular or launch a VM.

## Press kit

The [press page](https://spooktacular.io/press/) and its downloads use the original ghost and outlined Geist SemiBold lettering in `scripts/brand/`. The square mark belongs to Spooktacular. Keep the company ghost unboxed. Edit the descriptions and colors in `src/lib/press.mjs`.

After a local production build at the root path, use `npm run press` with Playwright Chromium, Poppler, FFmpeg with libx264 and zip installed. The script captures the local homepage without external requests, exports the hero at 30 fps, prints the brand guide and bundles the assets. Run `npm run previews` to refresh the social cards, then `npm run build` to include all the new files. Review the exports in `static/press-kit/` and commit them alongside their sources. Regular builds use the checked-in files.

## Hosting

Serve the contents of `website/build/` at the web root, including `.nojekyll`, `CNAME`, and `docs/`. Use directory indexes. Deep links map to generated HTML files. To preview under a prefix, set `BASE_PATH=/spooktacular` consistently for build, preview, and tests.

[Website CI](../.github/workflows/pages.yml) builds the site and handbook together on Linux. Pull requests run the site checks without deployment permissions. After a merge to main, the deploy job publishes the checked artifact at https://spooktacular.io/. Use the workflow’s manual run on main to republish. The MIT license page and copyright notices come from the root LICENSE file.
