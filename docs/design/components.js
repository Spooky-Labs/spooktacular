// Inline paths keep the icon set usable from file URLs as well as GitHub Pages.
const symbols = {
  download:'M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4',
  arrow:'M4 12h16m-6-6 6 6-6 6',
  external:'M6 18 18 6M6 6h12v12',
  copy:'M9 9h11v12H9zM5 15H3V3h11v2',
  terminal:'M4 5l7 7-7 7m9 0h7',
  network:'M9 3h6v6H9zM3 16h6v6H3zm12 0h6v6h-6zM6 16v-4h12v4M12 9v3',
  disk:'M5 4h14l3 10v6H2v-6zM2 14h20M6 17h1m3 0h1',
  running:'M7 4v16l13-8z',
  paused:'M8 5v14M16 5v14',
  stopped:'M5 5h14v14H5z',
  starting:'M20 12a8 8 0 1 1-8-8m0 4v5l3 2',
  failed:'M12 3 2 21h20zM12 10v4m0 3v.2',
  check:'m4 12 5 5L20 6',
  sun:'M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5',
  moon:'M20 15A9 9 0 0 1 9 3a9 9 0 1 0 11 12z',
  box:'M12 2 2 7v10l10 5 10-5V7zM2 7l10 5 10-5m-10 5v10',
  close:'M5 5l14 14M5 19 19 5'
};
function glyph(name) {
  return '<svg aria-hidden="true" viewBox="0 0 24 24" stroke="currentColor" stroke-width="1.8" fill="none" stroke-linecap="round" stroke-linejoin="round"><path d="'+symbols[name]+'"/></svg>';
}
function addGlyphs(parent) {
  parent.querySelectorAll('[data-icon]').forEach(el => {
    el.classList.add('glyph');
    el.innerHTML = glyph(el.dataset.icon);
    el.setAttribute('aria-hidden','true');
  });
}
const toast = document.createElement('div');
toast.className = 'toast';
toast.setAttribute('role','status');
document.body.append(toast);
let timeout;
function notify(message) {
  toast.textContent = message;
  clearTimeout(timeout);
  timeout = setTimeout(() => toast.textContent = '',2400);
}
async function copyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    notify('Copied to clipboard');
  } catch {
    window.prompt('Copy the selected text', text);
  }
}
document.querySelectorAll('.snippet').forEach(box=>{
  const copy = document.createElement('button');
  copy.className = 'btn square';
  copy.setAttribute('aria-label','Copy commands');
  copy.innerHTML = glyph('copy');
  copy.addEventListener('click',()=>copyText(box.querySelector('pre').innerText));
  box.append(copy);
});
addGlyphs(document);
