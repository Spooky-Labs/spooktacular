import { marked, type Token, type Tokens } from 'marked'
import type { releases } from './project.mjs'

export type ReleaseEntry = Awaited<ReturnType<typeof releases>>[number]

// Match the release highlights, excluding the install and verification boilerplate.
const terms: [string, RegExp][] = [
  ['OCI', /\b(OCI|registry)\b/i],
  ['APFS', /\bAPFS\b/i],
  ['EBS', /\bEBS\b/i],
  ['Snapshots', /\bsnapshots?\b/i],
  ['Monitoring', /\b(dashboard|stats|metrics)\b/i],
  ['Automation', /\b(noninteractive|automation|setup script)\b/i],
  ['Attestations', /\battestations?\b/i],
  ['Recipes', /\brecipes?\b/i],
  ['Swift', /\b(Swift|SwiftPM)\b/],
  ['Networking', /\b(MTU|IPv4|networking)\b/i],
  ['EC2 Mac', /\bEC2 Mac\b/i],
  ['Homebrew', /\bHomebrew\b/i],
  ['Installer', /\binstaller\b/i],
  ['SSH', /\b(ssh|host keys?)\b/i],
  ['Templates', /\b(templates?|clone)\b/i],
  ['Runners', /\brunners?\b/i],
  ['OpenClaw', /\bOpenClaw\b/i],
  ['CLI', /\b(CLI|command-line)\b/i],
]

function plain(tokens: Token[]): string {
  return tokens
    .map((t) => {
      if (t.type === 'html') return ''
      if ('tokens' in t && t.tokens) return plain(t.tokens)
      return 'text' in t ? t.text : ' '
    })
    .join('')
}

// Enhance only releases with the published testing format. Keep older notes readable as-is.
function testingGuide(tokens: Token[]) {
  const section = (heading: string) => {
    const index = tokens.findIndex(
      (t) => t.type === 'heading' && t.depth === 3 && t.text === heading,
    )
    if (index < 0) return []
    const after = tokens.slice(index + 1)
    const end = after.findIndex((t) => t.type === 'heading' && t.depth <= 3)
    return end < 0 ? after : after.slice(0, end)
  }
  const [first, ...more] = section('Testing focus areas')
  if (first?.type !== 'table') return
  const table = first as Tokens.Table
  if (
    table.header.map((cell) => cell.text).join('|') !== 'Scenario|Try this|Expected result' ||
    !table.rows.length ||
    table.rows.some((row) => row.length !== 3 || row.some((cell) => !cell.text.trim()))
  )
    return
  const setup = section('Setup and prerequisites')
  const issues = section('Known issues')
  const feedback = section('How to report feedback')
  if (!setup.length || !issues.length || !feedback.length) return
  return { setup, checks: table.rows, more, issues, feedback }
}

export function highlights(entry: ReleaseEntry) {
  const tokens = marked.lexer(entry.body).filter((t) => t.type !== 'space' && t.type !== 'html')
  const first = tokens[0]
  if (first?.type === 'heading' && /^Spooktacular( v?[\d.]+)? for Apple Silicon$/i.test(first.text))
    tokens.shift()
  const lines: string[] = []
  for (const token of tokens) {
    if (token.type === 'heading' && lines.length) break
    if (token.type === 'list') lines.push(...token.items.map((item: Tokens.ListItem) => item.text))
    else if (token.type === 'paragraph' || token.type === 'heading') lines.push(token.text)
  }
  const prose = lines.join(' ')
  const text = plain(marked.Lexer.lexInline(prose))
  const topics = terms.filter(([, pattern]) => pattern.test(text)).map(([name]) => name)
  if (entry.tag.startsWith('desktop-v')) topics.unshift('Desktop')
  const title = entry.name.replace(/^Spooktacular\s+/i, '').trim()
  const descriptive = title && title !== entry.tag && title !== entry.tag.replace(/^v/, '')
  const compare = text.match(
    /^Full Changelog:\s+https:\/\/github\.com\/[^/]+\/[^/]+\/compare\/([^/]+)\.\.\.([^/]+)$/,
  )
  const summary = lines.flatMap((line) => line.split(/(?<=[.!?])\s+(?=[A-Z])/))
  const headline = descriptive
    ? title
    : compare
      ? 'Changes from ' + compare[1] + ' to ' + compare[2]
      : plain(marked.Lexer.lexInline(summary.shift() ?? ''))
  const version = /^v?(\d+)\.(\d+)\.(\d+)$/.exec(entry.tag)
  const kind = entry.prerelease
    ? 'Pre-release'
    : !version
      ? 'Release'
      : Number(version[3])
        ? 'Patch'
        : Number(version[2])
          ? 'Minor'
          : 'Major'
  return {
    tokens,
    guide: testingGuide(tokens),
    topics,
    headline,
    kind,
    description: marked.Lexer.lexInline(compare ? '' : (summary[0] ?? '')),
  }
}
