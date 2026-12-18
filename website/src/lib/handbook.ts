import { hydrate } from 'svelte'
import DocsHeader from './DocsHeader.svelte'
import { docs } from './links'

type Entry = [string, string, string]
export function enhance(target: HTMLElement) {
  hydrate(DocsHeader, { target })
  const field = document.querySelector<HTMLInputElement>('#doc-search')!
  const matches = document.getElementById('matches')!
  field.closest<HTMLElement>('.finder')!.hidden = false
  let index: Promise<Entry[]> | undefined
  field.addEventListener('input', async () => {
    const q = field.value.trim().toLowerCase()
    matches.hidden = !q
    if (!q) return
    matches.textContent = 'Searching…'
    try {
      index ??= fetch(docs + 'search.json').then((response) => {
        if (!response.ok) throw Error('Unavailable')
        return response.json()
      })
      const entries = await index
      if (q !== field.value.trim().toLowerCase()) return
      const rows = entries
        .filter(([title]) => title.toLowerCase().includes(q))
        .sort(([a], [b]) => a.toLowerCase().indexOf(q) - b.toLowerCase().indexOf(q))
        .slice(0, 12)
      matches.textContent = rows.length ? '' : 'No matches. Try a command or a Swift type.'
      for (const [name, path, group] of rows) {
        if (!path.startsWith(docs)) continue
        const link = document.createElement('a')
        link.href = path
        const label = document.createElement('small')
        label.textContent = group
        link.append(label, name)
        link.onclick = () => {
          matches.hidden = true
          field.value = ''
        }
        matches.append(link)
      }
    } catch {
      index = undefined
      matches.textContent = 'Search unavailable. Browse the chapters below.'
    }
  })
  field.addEventListener('keydown', (e) => {
    if (!matches.hidden && e.key === 'Enter') matches.querySelector('a')?.click()
    if (e.key === 'Escape') {
      matches.hidden = true
      field.value = ''
    }
  })
  for (const block of document.querySelectorAll<HTMLElement>('.listing')) {
    const button = document.createElement('button')
    button.textContent = 'Copy'
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(block.querySelector('code')!.textContent ?? '')
        button.textContent = 'Copied'
      } catch {
        button.textContent = 'Select text'
      }
      setTimeout(() => (button.textContent = 'Copy'), 2000)
    })
    block.append(button)
  }
}
