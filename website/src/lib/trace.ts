// Animate the routes in dependency order, including parallel branches.
// Without Mermaid's SVG annotations the complete static graph remains usable.
export function trace(root: HTMLElement) {
  const animations: Animation[] = []
  const edges = [...root.querySelectorAll<SVGGElement>('.edge[data-ast]')].map((group) => {
    const [from, to] = group.dataset.ast!.slice(2).split('>')
    return { group, from, to }
  })
  const grouped = !!root.querySelector('.cluster')
  const levels = new Map<string, number>()
  for (const node of root.querySelectorAll<SVGGElement>('.node[data-id]')) {
    const id = node.dataset.id!
    if (!edges.some((edge) => edge.to === id))
      levels.set(id, grouped && !node.classList.contains('start') ? 1 : 0)
  }
  // A merge waits for the longest incoming route. Bound traversal for cycles.
  for (let pass = 0; pass < edges.length; pass++) {
    let advanced = false
    for (const { to } of edges) {
      if (levels.has(to)) continue
      const parents = edges
        .filter((edge) => edge.to === to)
        .map((edge) => levels.get(edge.from) ?? -1)
      if (parents.includes(-1)) continue
      levels.set(to, 1 + Math.max(...parents))
      advanced = true
    }
    if (!advanced) break
  }
  const step = Math.min(560, 3600 / Math.max(1, ...levels.values()))
  for (const { group, from } of edges) {
    const line = group.querySelector<SVGPathElement>('path:not(.marker)')
    if (!line || !levels.has(from)) continue
    const delay = levels.get(from)! * step
    const length = line.getTotalLength()
    animations.push(
      line.animate(
        [
          { strokeDasharray: length + ' ' + length, strokeDashoffset: length, strokeWidth: 2.5 },
          { strokeDasharray: length + ' ' + length, strokeDashoffset: 0, strokeWidth: 1.35 },
        ],
        { duration: step, delay, fill: 'backwards', easing: 'ease-in-out' },
      ),
    )
    const marker = group.querySelector('.marker')
    if (marker)
      animations.push(
        marker.animate([{ opacity: 0 }, { opacity: 1 }], {
          delay: delay + step * 0.82,
          duration: 120,
          fill: 'backwards',
        }),
      )
  }
  for (const node of root.querySelectorAll<SVGGElement>('.node[data-id]')) {
    const level = levels.get(node.dataset.id!)
    if (!level) continue
    animations.push(
      node.animate([{ opacity: 0.45 }, { opacity: 1 }], {
        delay: level * step - 120,
        duration: 260,
        fill: 'backwards',
      }),
    )
  }
  return () => animations.forEach((animation) => animation.cancel())
}
