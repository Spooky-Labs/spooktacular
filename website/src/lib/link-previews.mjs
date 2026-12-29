export const origin = 'https://spooktacular.io/'

// Cards use the same Mac mini components as the guides. Keep the headline
// short enough to read in a chat thread.
export const cards = {
  home: ['macOS VMs on\nApple Silicon', 'host'],
  features: ['Prepare a Mac\nbefore boot', 'stage'],
  server: ['Spooktacular\nServer', 'network'],
  desktop: ['Spooktacular\nDesktop', 'host'],
  launchtemplates: ['Launch a group\nof VMs', 'branch'],
  registry: ['Share a VM\ntemplate', 'registry'],
  downloads: ['Install\nSpooktacular', 'install'],
  roadmap: ['Roadmap', 'branch'],
  changelog: ['Changelog', 'stack'],
  press: ['Press kit', 'host'],
  license: ['MIT License', 'host'],
  docs: ['Documentation', 'host'],
  installation: ['Installation\nguide', 'install'],
  gettingstarted: ['Start your first\nvirtual Mac', 'first'],
  commands: ['Command\nreference', 'network'],
  aws: ['Deploy on\nAWS EC2 Mac', 'host'],
  benchmarking: ['Benchmark on\nAWS EC2 Mac', 'benchmark'],
  servertesting: ['Spooktacular\nServer testing', 'network'],
  architecture: ['Inside a VM’s\nfirst boot', 'stage'],
  environments: ['Install a runner\nat first boot', 'stage'],
  guestaccess: ['Install keys\nbefore boot', 'stage'],
  independentstorage: ['One disk\nper guest', 'disks'],
  lifecycle: ['Shutdown\nand restart', 'host'],
  storage: ['Snapshots\nand templates', 'stack'],
  tutorial: ['Check a VM\nbefore a build', 'preflight'],
  api: ['Swift\nimplementation', 'host'],
}

export function preview(path) {
  const section = path.startsWith('docs/documentation/spookcore/')
    ? 'api'
    : path.startsWith('docs/tutorials/')
      ? 'tutorial'
      : (path.split('/').filter(Boolean).at(-1) ?? 'home')
  const id = Object.hasOwn(cards, section) ? section : 'docs'
  const [heading] = cards[id]
  return { id, alt: 'Spooktacular — ' + heading.replaceAll(/\s+/g, ' ') }
}
