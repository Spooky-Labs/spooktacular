import { readFile, readdir } from 'node:fs/promises'
import { posix } from 'node:path'
import { Marked, Renderer } from 'marked'
import { repository } from '../src/lib/release.mjs'

const root = 'documentation/spookcore'
const guides = 'documentation/spooktacular/'
const course = 'tutorials/spooktacular'
const special = {
  Overview: guides + 'architecture',
  RunnerSetup: guides + 'environments',
  EC2Retest: guides + 'ec2-retest',
  EC2Storage: guides + 'ec2-storage',
  SwiftConcurrency: guides + 'swift-concurrency',
  Tutorial: course,
  FirstSession: course + '/firstsession',
  SpookCore: root,
  CLI: root + '/cli',
  Spook: root + '/spook',
  ArgumentParser: root + '/argumentparser',
  Manager: root + '/manager',
  Virtualization: root + '/virtualization',
}
const diagrams = {
  'run.svg': 'Control',
  'shutdown.svg': 'Shutdown',
  'access.svg': 'Access',
  'job.svg': 'Job',
  'layers.svg': 'Layers',
}
const escape = (text) =>
  text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')

function article(source, markdown, routes, base, sequence) {
  const route = routes.get(source)
  const implementation = route.startsWith(root)
  const kind = implementation ? 'Implementation' : route.startsWith(course) ? 'Tutorial' : 'Guide'
  const toc = []
  const ids = new Set()
  const renderer = new Renderer()

  function resolve(href) {
    if (/^https?:\/\//.test(href) || href.startsWith('#')) return href
    const [file, hash = ''] = href.split('#')
    const target = posix.join(posix.dirname(source), file)
    if (/^(?:\.\.|\/)/.test(target) || href.includes(':'))
      throw Error(source + ': invalid link ' + href)
    const path = routes.get(target)
    if (
      target.startsWith('Documentation/') &&
      !path &&
      target !== 'Documentation/Reference/Homebrew.md'
    )
      throw Error('Missing guide ' + target)
    const url = path ? base + path + '/' : repository + '/blob/main/' + target
    return url + (hash ? '#' + hash : '')
  }

  renderer.link = function ({ href, tokens }) {
    return '<a href="' + escape(resolve(href)) + '">' + this.parser.parseInline(tokens) + '</a>'
  }
  renderer.heading = function ({ depth, text, tokens }) {
    const label = text.replaceAll('`', '')
    const legacy = label.replace(/[^\w -]/g, '').replaceAll(' ', '-')
    const anchor = legacy.toLowerCase()
    if (!anchor || ids.has(anchor)) throw Error(source + ': invalid or duplicate heading ' + label)
    ids.add(anchor)
    if (depth === 2) toc.push({ text: label, anchor })
    const alias = legacy === anchor ? '' : '<span id="' + legacy + '"></span>'
    return (
      '<h' +
      depth +
      ' id="' +
      anchor +
      '">' +
      alias +
      '<a href="#' +
      anchor +
      '">' +
      this.parser.parseInline(tokens) +
      '</a></h' +
      depth +
      '>\n'
    )
  }
  renderer.code = ({ text, lang }) =>
    '<div class="listing" data-language="' +
    escape(lang || 'text') +
    '"><pre><code>' +
    escape(text) +
    '</code></pre></div>\n'
  renderer.image = ({ href, text }) => {
    if (!/^Documentation\/Assets\/[\w-]+\.svg$/.test(posix.join(posix.dirname(source), href)))
      throw Error(source + ': unexpected image ' + href)
    const file = posix.basename(href)
    return Object.hasOwn(diagrams, file)
      ? sequence(diagrams[file], text)
      : '<img loading="lazy" src="' +
          posix.join(base, '../assets/', file) +
          '" alt="' +
          escape(text) +
          '">'
  }
  renderer.paragraph = function ({ tokens }) {
    const body = this.parser.parseInline(tokens)
    return tokens.length === 1 && tokens[0].type === 'image' ? body : '<p>' + body + '</p>\n'
  }
  // The tutorial uses native disclosures so its answers also work on GitHub.
  renderer.html = ({ text }) => {
    if (/<(?!\/?(?:details|summary|strong)>)/.test(text))
      throw Error(source + ': unsupported HTML ' + text)
    return text
  }

  const parser = new Marked().setOptions({ renderer })
  const [heading, intro, ...sections] = markdown.trim().split(/\n\n/)
  if (!heading.startsWith('# ') || !intro)
    throw Error('Expected title and introduction in ' + source)
  const title = heading.slice(2).replace(/^\p{Extended_Pictographic}\uFE0F? /u, '')
  return {
    route,
    source,
    title,
    kind,
    toc,
    canonical: 'docs/' + route + '/',
    pageTitle: title + ' · Spooktacular Docs',
    description: intro.replace(/\[([^\]]+)\]\([^)]+\)/g, '$1').replace(/[*`]/g, ''),
    lead: parser.parseInline(intro),
    html: parser.parse(sections.join('\n\n')),
    parent:
      implementation && route !== root ? '<a href="' + base + root + '/">Implementation</a>' : '',
  }
}

export async function handbook(base, sequence) {
  const routes = new Map()
  for (const folder of ['Guides', 'Reference', 'Architecture', 'Testing']) {
    const dir = 'Documentation/' + folder
    for (const file of (await readdir('../' + dir)).sort()) {
      if (!file.endsWith('.md') || file === 'Homebrew.md' || file === 'GeneratedCommands.md')
        continue
      const stem = file.slice(0, -3)
      const route = special[stem] ?? guides + stem.toLowerCase()
      if ([...routes.values()].includes(route)) throw Error('Duplicate handbook route ' + route)
      routes.set(dir + '/' + file, route)
    }
  }
  const help = 'Documentation/Reference/GeneratedCommands.md'
  routes.set(help, guides + 'commands')
  const pages = []
  const index = []
  for (const source of routes.keys()) {
    if (source === help) continue
    let markdown = await readFile('../' + source, 'utf8')
    if (source === 'Documentation/Reference/Commands.md') {
      const reference = await readFile('../' + help, 'utf8')
      const start = reference.indexOf('## Global options')
      if (start < 0) throw Error('Missing generated command reference')
      markdown += '\n' + reference.slice(start)
    }
    const page = article(source, markdown, routes, base, sequence)
    pages.push(page)
    const url = base + page.route + '/'
    index.push([page.title, url, page.kind])
    for (const item of page.toc) index.push([item.text, url + '#' + item.anchor, page.title])
  }
  const intro = pages.find((page) => page.route === course)
  pages.push({ ...intro, route: course + '/from-the-host-to-the-guest' })
  pages.push({
    route: '',
    source: 'Documentation/README.md',
    title: 'Documentation',
    canonical: 'docs/',
    pageTitle: 'Documentation · Spooktacular Docs',
    description:
      'Run a VM on Apple Silicon, share a template through an OCI registry and manage multiple Macs with the Server and Desktop previews.',
    kind: 'Start here',
    html: '',
    lead: '',
    parent: '',
    toc: [],
  })
  return { pages, index }
}
