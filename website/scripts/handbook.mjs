// Read DocC render nodes at build time. Escape prose and declarations here,
// and fail on new block types so an SDK change can't silently drop content.
import { readFile, readdir } from 'node:fs/promises'
import { join } from 'node:path'

const esc = (value) =>
  String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
const plain = (items, refs) =>
  items
    ?.map((i) => i.text ?? i.code ?? refs?.[i.identifier]?.title ?? plain(i.inlineContent, refs))
    .join('') ?? ''
const list = (items, fn) => (items ?? []).map(fn).join('')
const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '-')
const root = 'documentation/spookcore'
const course = 'tutorials/spooktacular'
const chapter = course + '/from-the-host-to-the-guest'

function code(lines, syntax = 'shell') {
  return `<div class="listing" data-language="${esc(syntax)}"><pre><code>${esc(lines.join('\n'))}</code></pre></div>`
}

function renderNode(d, route, base, known, sequence) {
  const ref = (id) => d.references[id]
  const toc = []
  function link(id, label) {
    const r = ref(id)
    const title = esc(label ?? r?.title ?? id.split('/').at(-1))
    if (!r?.url) return title
    let url = r.url
    if (url.startsWith('/')) {
      const [target, anchor] = url.slice(1).split('#')
      if (!known.has(target)) throw Error('Unresolved DocC path ' + target)
      url = base + target + '/' + (anchor ? '#' + anchor : '')
    } else if (!/^https?:\/\//.test(url)) return title
    return `<a href="${esc(url)}">${title}</a>`
  }
  function heading(text, anchor = slug(text)) {
    if (toc.some((item) => item.anchor === anchor)) anchor += '-' + toc.length
    toc.push({ text, anchor })
    return `<h2 id="${esc(anchor)}"><a href="#${esc(anchor)}">${esc(text)}</a></h2>`
  }
  function media(id) {
    if (!id) return ''
    const name = /^(Control|Access|Shutdown)\.png$/.exec(id)?.[1]
    return name ? sequence(name, ref(id).alt) : blocks([{ type: 'image', identifier: id }])
  }
  function blocks(items) {
    return list(items, (item) => {
      const inner = () => blocks(item.inlineContent)
      switch (item.type) {
        case 'text':
          return esc(item.text)
        case 'codeVoice':
          return '<code>' + esc(item.code) + '</code>'
        case 'reference':
          return link(
            item.identifier,
            item.overridingTitle ??
              (item.overridingTitleInlineContent
                ? plain(item.overridingTitleInlineContent)
                : undefined),
          )
        case 'strong':
        case 'emphasis': {
          const tag = item.type === 'strong' ? 'strong' : 'em'
          return `<${tag}>${inner()}</${tag}>`
        }
        case 'image': {
          const image = ref(item.identifier)
          if (item.identifier === 'banner.png') return ''
          return ['light', 'dark']
            .map((mode) => {
              const variants = image.variants.filter((v) => v.traits.includes(mode))
              const src = variants.find((v) => v.traits.includes('1x')) ?? variants[0]
              if (!src) return ''
              const url = ({ url }) => {
                if (!url.startsWith('/images/')) throw Error('Unexpected DocC image URL')
                return esc(base + url.slice(1))
              }
              const retina = variants.find((v) => v.traits.includes('2x'))
              const set = retina ? ` srcset="${url(retina)} 2x"` : ''
              const cls = image.variants.some((v) => v.traits.includes('dark'))
                ? ` class="figure-${mode}"`
                : ''
              return `<img loading="lazy"${cls} src="${url(src)}"${set} alt="${esc(image.alt)}"/>`
            })
            .join('')
        }
        case 'paragraph': {
          // Keep the static artwork in the Xcode archive. On the site each
          // diagram uses the shared Mac mini drawing and DocC's alt text.
          const [itemImage] = item.inlineContent
          if (item.inlineContent.length === 1 && itemImage.type === 'image')
            return media(itemImage.identifier)
          return '<p>' + inner() + '</p>'
        }
        case 'heading':
          return item.text === 'Overview'
            ? `<span id="${esc(item.anchor)}"></span>`
            : heading(item.text, item.anchor)
        case 'aside':
          return `<aside><strong>${esc(item.name ?? item.style)}</strong>${blocks(item.content)}</aside>`
        case 'codeListing':
          return code(item.code, item.syntax)
        case 'termList':
          return (
            '<dl>' +
            list(
              item.items,
              (i) =>
                '<dt>' +
                blocks(i.term.inlineContent) +
                '</dt><dd>' +
                blocks(i.definition.content) +
                '</dd>',
            ) +
            '</dl>'
          )
        case 'orderedList':
        case 'unorderedList': {
          const tag = item.type === 'orderedList' ? 'ol' : 'ul'
          return (
            `<${tag}>` + list(item.items, (i) => '<li>' + blocks(i.content) + '</li>') + `</${tag}>`
          )
        }
        default:
          throw Error(route + ': unknown content ' + item.type)
      }
    })
  }
  function topics(section) {
    const ids = section.identifiers ?? section.mentions
    if (!ids?.length) return ''
    return (
      heading(section.title ?? 'Mentioned in', section.anchor) +
      '<ul class="topics">' +
      list(ids, (id) => {
        const r = ref(id)
        return `<li>${link(id)}${r?.abstract?.length ? '<p>' + blocks(r.abstract) + '</p>' : ''}</li>`
      }) +
      '</ul>'
    )
  }
  function section(s) {
    switch (s.kind) {
      case 'content':
        return blocks(s.content)
      case 'parameters':
        return (
          heading('Parameters') +
          '<dl>' +
          list(
            s.parameters,
            (p) => '<dt><code>' + esc(p.name) + '</code></dt><dd>' + blocks(p.content) + '</dd>',
          ) +
          '</dl>'
        )
      case 'declarations':
        return list(
          s.declarations,
          (decl) =>
            '<pre><code>' +
            list(decl.tokens, (t) => (t.identifier ? link(t.identifier, t.text) : esc(t.text))) +
            '</code></pre>',
        )
      case 'mentions':
        return topics(s)
      case 'hero':
        return (
          blocks(s.content) +
          media(s.image) +
          (s.action ? '<p>' + blocks([s.action]) + '</p>' : '')
        )
      case 'volume':
        return (
          blocks(s.content) +
          list(
            s.chapters,
            (c) =>
              heading(c.name) +
              blocks(c.content) +
              media(c.image) +
              list(c.tutorials, (id) => '<p>' + link(id) + '</p>'),
          )
        )
      case 'tasks':
        return list(
          s.tasks,
          (t) =>
            heading(t.title, t.anchor) +
            list(t.contentSection, (i) => blocks(i.content) + media(i.media)) +
            list(
              t.stepsSection,
              (i) =>
                blocks(i.content) + (i.code ? code(ref(i.code).content) : '') + blocks(i.caption),
            ),
        )
      case 'assessments':
        return (
          heading('Check your understanding', s.anchor) +
          list(
            s.assessments,
            (q) =>
              blocks(q.title) +
              blocks(q.content) +
              list(
                q.choices,
                (c) =>
                  `<details><summary>${blocks(c.content)}</summary><strong>${c.isCorrect ? 'Correct' : 'Try again'}</strong>${blocks(c.justification)}</details>`,
              ),
          )
        )
      default:
        throw Error(route + ': unknown section ' + s.kind)
    }
  }
  const html =
    list(d.primaryContentSections, section) +
    list(d.sections, section) +
    list(d.relationshipsSections, topics) +
    list(d.topicSections, topics) +
    list(d.seeAlsoSections, topics)
  const parents = d.hierarchy?.paths?.[0] ?? []
  const title = d.metadata.title
  const qualified =
    route === root
      ? 'Swift API'
      : route.startsWith(root + '/')
        ? [...parents.slice(1).map((id) => ref(id)?.title), title].filter(Boolean).join('.')
        : title
  const summary =
    plain(d.abstract, d.references).trim() ||
    (route.startsWith(course)
      ? 'Check the host service, inspect a virtual Mac and confirm SSH access before starting a build.'
      : 'Swift reference for ' + qualified + ' in Spooktacular.')
  return {
    route,
    title,
    canonical: 'docs/' + route + '/',
    pageTitle: qualified + ' · Spooktacular Docs',
    description: summary,
    lead: blocks(d.abstract),
    html,
    toc,
    parent: parents.length ? link(parents.at(-1)) : '',
    kind: d.metadata.roleHeading ?? (route.startsWith(course) ? 'Tutorial' : 'Guide'),
  }
}

export async function handbook(base, sequence) {
  const folder = '../build/WebsiteDocumentation/site/data'
  const files = (await readdir(folder, { recursive: true }))
    .filter((p) => p.endsWith('.json'))
    .sort()
  const known = new Set([...files.map((p) => p.slice(0, -5)), chapter])
  const pages = []
  const index = []
  for (const file of files) {
    const node = JSON.parse(await readFile(join(folder, file), 'utf8'))
    const page = renderNode(node, file.slice(0, -5), base, known, sequence)
    pages.push(page)
    const url = base + page.route + '/'
    const api = page.route.startsWith(root)
    index.push([page.title, url, api ? 'Swift API' : page.kind])
    if (!api)
      for (const item of page.toc) index.push([item.text, url + '#' + item.anchor, page.title])
  }
  const intro = pages.find((p) => p.route === course)
  pages.push({ ...intro, route: chapter })
  pages.push({
    route: '',
    title: 'Documentation',
    canonical: 'docs/',
    pageTitle: 'Documentation · Spooktacular Docs',
    description:
      'Install Spooktacular, run a pair of macOS guests and manage their disks from the command line.',
    kind: 'Start here',
    html: '',
    lead: '',
    parent: '',
    toc: [],
  })
  return { pages, index }
}
