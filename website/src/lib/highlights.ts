import { marked, type Token, type Tokens } from 'marked'
import type { releases } from './project.mjs'

export type ReleaseEntry = Awaited<ReturnType<typeof releases>>[number]

// Match the release highlights, excluding the install and verification boilerplate.
const terms: [string, RegExp][] = [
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
    topics,
    headline,
    kind,
    description: marked.Lexer.lexInline(compare ? '' : (summary[0] ?? '')),
  }
}
