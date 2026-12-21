// Small GitHub scenes. Each makes one pass and rests on its complete frame.
import { mkdir, readFile, writeFile } from "node:fs/promises";

const out = new URL("../../../.github/art/", import.meta.url);
const mark = await readFile(new URL("ghost.svg", import.meta.url), "utf8");
const ghost = mark.match(/<path [^>]+\/>/)[0];
const frame =
  '<rect x="1" y="5" width="48" height="36" rx="5"/><path d="M1 14h48M7 10h1m4 0h1m4 0h1"/>';
const terminal = frame + '<path d="m10 22 5 5-5 5m10 0h7"/>';
const check = '<path d="m13 24 8 8 16-17"/>';
const scenes = {
  community: [
    "Make room for each other",
    '<path d="M5 5h23q3 0 3 3v12H16l-9 7v-7H5q-3 0-3-3V8q0-3 3-3z"/>',
    '<path d="M23 25h24v12h-6v6l-8-6H23z"/>',
  ],
  bug: [
    "Trace a failure",
    terminal,
    '<circle cx="34" cy="25" r="10"/><path d="m41 32 9 9m-16-21v5m0 4v.1"/>',
  ],
  feature: [
    "Propose a new path",
    '<path d="M9 37h12q6 0 6-6V15q0-6 6-6h8"/><circle cx="6" cy="37" r="3"/><circle cx="44" cy="9" r="3"/>',
    '<path d="M21 37h12m8-7v14m-7-7h14"/>',
  ],
  accessibility: [
    "Follow keyboard focus",
    '<rect x="1" y="10" rx="4" width="48" height="26"/><path d="M7 17h2m5 0h2m5 0h2M7 23h2m5 0h2m5 0h2M12 30h15"/>',
    '<rect x="28" y="14" width="17" height="17" rx="3"/><path d="M40 19v5h-7m2-2-2 2 2 2"/>',
  ],
  documentation: [
    "Correct a page",
    '<path d="M10 3h20l10 10v30H10zM30 3v10h10M17 19h16m-16 6h11m-11 6h7"/>',
    '<path d="m28 34 15-15 5 5-15 15-7 2zM40 22l5 5"/>',
  ],
  question: [
    "Ask a question",
    '<path d="M9 6h32q6 0 6 6v16q0 6-6 6H21L10 43v-9q-7 0-7-6V12q0-6 6-6z"/>',
    '<path d="M20 16a5 5 0 1 1 7 5q-2 1-2 3m0 4v.1"/>',
  ],
  showcase: [
    "Share your build",
    '<path d="m5 15 20-11 20 11-20 11zM5 15v17l20 11 20-11V15M25 26v17"/>',
    '<path d="m5 24 20 11 20-11M36 10v-8m-4 4h8"/>',
  ],
  review: ["Review a change", frame, check],
  contribute: [
    "Merge a tested branch",
    '<path d="M10 11v24"/><circle cx="10" cy="7" r="4"/><circle cx="10" cy="39" r="4"/><circle cx="40" cy="7" r="4"/>',
    '<path d="M40 11v5q0 10-10 10H11m6-6-6 6 6 6"/>',
  ],
  security: [
    "Verify a release",
    '<path d="M25 3q9 6 20 7 0 25-20 34Q5 35 5 10q11-1 20-7z"/>',
    check,
  ],
  support: [
    "Check host health",
    frame,
    '<path d="M6 28h9l4-8 6 15 5-11 3 4h11"/>',
  ],
  migrate: [
    "Move guest access to your own tools",
    terminal,
    '<path d="M30 25h19m-6-6 6 6-6 6"/>',
  ],
};

if (!process.argv.includes("--check")) await mkdir(out, { recursive: true });
for (const [name, [title, outline, accent]] of Object.entries(scenes)) {
  const motion =
    {
      bug: "scan",
      documentation: "write",
      feature: "turn",
      accessibility: "press",
      support: "trace",
      review: "trace",
      security: "trace",
      contribute: "trace",
      migrate: "slide",
    }[name] ?? "reveal";
  const effect = {
    scan: "0%{transform:translate(-16px,2px)}55%{transform:translate(-6px,-4px)}",
    write: "from{transform:translate(7px,-7px)}",
    turn: "from{transform:rotate(-90deg) scale(.6)}",
    press: "50%{transform:scale(.8)}",
    trace:
      "from{stroke-dasharray:90;stroke-dashoffset:90}to{stroke-dasharray:90;stroke-dashoffset:0}",
    slide: "from{transform:translateX(-9px)}",
    reveal: "from{transform:translateY(4px)}",
  }[motion];
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="176" height="56" viewBox="0 0 176 56">
<title>${title}</title>
<style>
svg{color:#24292f;--signal:#006b53}
@media(prefers-color-scheme:dark){svg{color:#e6edf3;--signal:#59ffd7}}
@media(prefers-reduced-motion:no-preference){
  .ghost{animation:lift 1.2s ease-in-out}
  .pulse{animation:send 1.25s ease-in-out both}
  .result{transform-box:fill-box;transform-origin:center;animation:reveal .72s 1s ease-out backwards}
}
@keyframes lift{50%{transform:translateY(-5px)}}
@keyframes send{from{transform:translateX(-62px)}to{transform:translateX(0)}}
@keyframes reveal{${effect}}
</style>
<g transform="translate(3 8) scale(1.25)" fill="currentColor"><g class="ghost">${ghost}</g></g>
<g fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
<path d="M47 28h62" opacity=".5" stroke-dasharray="2 5"/>
<circle class="pulse" cx="109" cy="28" r="3" fill="var(--signal)" stroke="none"/>
<g transform="translate(121 5)">${outline}<g class="result" stroke="var(--signal)" stroke-width="2.7">${accent}</g></g>
</g></svg>
`;
  const path = new URL(name + ".svg", out);
  if (process.argv.includes("--check")) {
    if ((await readFile(path, "utf8")) !== svg)
      throw Error("Regenerate " + path.pathname);
  } else await writeFile(path, svg);
}
