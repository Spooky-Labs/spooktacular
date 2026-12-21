import { render } from 'svelte/server'
import App from './App.svelte'
import Project from './lib/Project.svelte'
import type { SitePage } from './lib/pages'
export { pages } from './lib/pages'

export function prerender(page: SitePage) {
  return render(App, { props: { page, Project } })
}

import Workflow from './lib/Workflow.svelte'
import Layers from './lib/Layers.svelte'
import Sequence from './lib/Sequence.svelte'
export function sequence(name: string, label: string) {
  if (name === 'Layers') return render(Layers, { props: { label } }).body
  if (name === 'Control') return render(Workflow, { props: { name } }).body
  return render(Sequence, { props: { name, label } }).body
}

import Docs from './lib/Docs.svelte'
import DocsHeader from './lib/DocsHeader.svelte'
import type { ComponentProps } from 'svelte'

export function renderDoc(doc: ComponentProps<typeof Docs>['doc']) {
  const header = render(DocsHeader)
  const content = render(Docs, { props: { doc } })
  return {
    head: header.head + content.head,
    body: '<div id="docs-header">' + header.body + '</div>' + content.body,
  }
}

import Scene from './lib/Scene.svelte'

export function scene(name: string, ghost: string) {
  return render(Scene, { props: { name, ghost } }).body
}
