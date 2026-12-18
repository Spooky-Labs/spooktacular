import { palette } from '../../src/lib/press.mjs'

export function guide(fonts, art) {
  const sheets = [
    [
      'Identity',
      'Two marks, two uses.',
      `
  <p>Use the rounded square when you name the product. Use the standalone ghost when you credit the company behind it.</p>
  ${['spooktacular', 'spooky-labs']
    .map(
      (id, i) => `
  <div class="samples">${['black', 'white'].map((color) => `<div>${art[id + '-horizontal-' + color]}</div>`).join('')}</div>
  <h2>${i ? 'Spooky Labs Inc.' : 'Spooktacular'}</h2>
  <p>${i ? 'Use the unboxed ghost for the company. The wordmark reads “Spooky Labs”. Use the full company name in legal credits.' : 'Keep the black tile and white ghost together on light surfaces. On dark surfaces, use the white tile with the black ghost.'}</p>`,
    )
    .join('')}
  `,
    ],
    [
      'Placement',
      'Give the ghost room.',
      `
  <p>Measure from the edge of the symbol. Leave at least one quarter of its height clear on every side, including when it sits beside a headline.</p>
  <div class="measure"><div>${art['spooktacular-mark-black']}</div><div>${art['spooky-labs-mark-black']}</div></div>
  <h2>Size and alignment</h2>
  <p>Use a 32 px symbol or larger in navigation. Reserve smaller sizes for browser tabs. Give horizontal lockups at least 160 px of width and stacked lockups at least 128 px. Switch to the symbol if the words would be hard to read.</p>
  <h2>Keep the pixel grid intact</h2>
  <p>Scale the artwork uniformly. Match the visible height of the name and symbol. Keep the original spacing and corners. Avoid rotation, gradients, drop shadows and extra outlines. Keep photos and busy textures outside the clear space.</p>
  <h2>Choose the right file</h2>
  <p>Use SVG on the web, transparent PNG in slides and EPS for print. The vector wordmarks include letter outlines so no font installation is required.</p>`,
    ],
    [
      'Type and color',
      'Geist and Geist Mono',
      `
  <p>Set headlines in Geist SemiBold and body text in Geist Regular. Use Geist Mono for commands, paths and version numbers.</p>
  <div class="code">spookylabs$ spook run dev</div>
  <p>Get both families at <a href="https://vercel.com/font">vercel.com/font</a> under the SIL Open Font License.</p>
  <h2>Palette</h2><p>The marks use only black and white. Use green for terminal prompts and status indicators. Pick the darker green on white and mint on black.</p>
  <table><thead><tr><th>Color</th><th>Hex</th><th>RGB</th><th>CMYK %</th></tr></thead>
  <tbody>${palette.map(([name, hex, rgb, cmyk]) => `<tr><td><i style="background:${hex}"></i>${name}</td><td>${hex}</td><td>${rgb}</td><td>${cmyk}</td></tr>`).join('')}</tbody></table>
  <p class="small">CMYK values are starting points. Ask your printer for a proof with the intended stock and color profile.</p>
  `,
    ],
  ]
  return `<!doctype html><title>Spooktacular brand guide • Spooky Labs Inc.</title><style>
 ${fonts}
 @page{size:800px 1040px;margin:0}
 *{box-sizing:border-box}body{margin:0;color:#111;font:400 19px/1.48 Geist;print-color-adjust:exact}
 section{position:relative;padding:54px 60px;break-after:page}section:last-child{break-after:auto}
 header,footer{font:500 15px Mono;display:flex;align-items:center;justify-content:space-between}
 header{border-bottom:1px solid #ccc;padding-bottom:20px;color:#006b53}
 footer{position:absolute;top:963px;left:60px;right:60px;padding-top:18px;border-top:1px solid #ccc}
 h1{font:600 53px/1.1 Geist;letter-spacing:-.055em;margin:42px 0 16px}
 h2{font:600 25px/1.2 Geist;letter-spacing:-.035em;margin:26px 0 8px}
 p{margin:0;color:#424242}a{color:inherit;text-underline-offset:3px}
 .samples,.measure{display:flex;height:144px;margin:30px 0 0;border-radius:18px;overflow:hidden;background:#f5f5f5}
 .samples div,.measure{display:flex;align-items:center;justify-content:center}
 .samples div{width:50%}.samples div+div,.code{background:black}.samples svg{width:78%;height:auto}
 .measure{height:202px;gap:100px}.measure div{outline:1px dashed #888;padding:29px}.measure svg{width:116px;height:116px;display:block;outline:1px dashed #bbb}
 .code{padding:32px;margin:30px 0 18px;border-radius:16px;font:500 30px Mono;color:#59ffd7}
 table{border-collapse:collapse;width:100%;font:16px Mono;text-align:left;margin-top:16px}th,td{padding:13px 0;border-bottom:1px solid #ddd}
 i{display:inline-block;vertical-align:middle;border:1px solid #0002;border-radius:5px;width:24px;height:24px;margin-right:12px}.small{font-size:16px;margin-top:18px}
 </style>${sheets.map(([label, title, body], i) => `<section><header><span>Spooktacular / Brand guide</span>${label}</header><h1>${title}</h1>${body}<footer><a href="https://spooktacular.io/press/">spooktacular.io/press</a><span>Spooky Labs Inc. &nbsp; 0${i + 1} / 03</span></footer></section>`).join('')}`
}
