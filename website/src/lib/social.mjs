export const origin = 'https://spooktacular.io/'

// Cards use the same Mac mini components as the guides. Keep the headline
// short enough to read in a chat thread.
export const cards = {
  home: ['macOS VMs on\nApple Silicon', 'host'],
  features: ['A clean Mac\nfor every build', 'branch'],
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
  servertesting: ['Spooktacular\nServer preview', 'network'],
  architecture: ['How a VM\nstarts', 'host'],
  environments: ['Build a guest\nenvironment', 'branch'],
  guestaccess: ['SSH access\nfor CI', 'network'],
  independentstorage: ['One disk\nper guest', 'disks'],
  lifecycle: ['Shutdown\nand restart', 'host'],
  storage: ['Snapshots\nand templates', 'stack'],
  tutorial: ['Check a VM\nbefore a build', 'preflight'],
  api: ['Swift API\nreference', 'host'],
}

export function preview(path) {
  const id = path.startsWith('docs/documentation/spookcore/')
    ? 'api'
    : path.startsWith('docs/tutorials/')
      ? 'tutorial'
      : (path.split('/').filter(Boolean).at(-1) ?? 'home')
  const [heading] = cards[id]
  return { id, alt: 'Spooktacular — ' + heading.replaceAll(/\s+/g, ' ') }
}
