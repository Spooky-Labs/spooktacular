export const pages = {
  home: {
    path: '',
    title: 'Spooktacular — macOS VMs on Apple Silicon',
    description:
      'Run up to two macOS virtual machines on one Mac. Use the Spooktacular CLI to create and manage VMs on Apple Silicon or Amazon EC2 Mac.',
  },
  features: {
    path: 'features/',
    title: 'Features — Spooktacular',
    description:
      'Prepare a guest before boot, build on a clean virtual Mac, roll back a toolchain upgrade and reconnect to a remote guest. Explore examples for macOS and EC2 Mac.',
  },
  server: {
    path: 'server/',
    title: 'Spooktacular Server — Schedule VMs across Macs',
    description:
      'Connect Apple Silicon hosts, approve local VM profiles and preview placement for macOS and Linux guests. Learn how the private Server preview works.',
  },
  desktop: {
    path: 'desktop/',
    title: 'Spooktacular Desktop — Manage Macs and VMs',
    description:
      'Explore host capacity, find a VM and review launches from Mac, iPad or iPhone. See what you can do in the private Spooktacular Desktop preview.',
  },
  roadmap: {
    path: 'roadmap/',
    title: 'Roadmap — Spooktacular',
    description:
      'Follow Spooktacular development priorities and progress on macOS VM storage, CI, networking and EC2 Mac operations.',
  },
  changelog: {
    path: 'changelog/',
    title: 'Changelog — Spooktacular',
    description:
      'Read Spooktacular release notes, upgrade instructions and changes to the spook CLI from GitHub Releases.',
  },
  press: {
    path: 'press/',
    title: 'Press kit — Spooktacular',
    description:
      'Download Spooktacular and Spooky Labs logos, product images, brand guidelines and a short introduction for articles and talks.',
  },
  license: {
    path: 'license/',
    title: 'MIT License — Spooktacular',
    description: 'Read the MIT License for Spooktacular, an open source project from Spooky Labs.',
  },
  downloads: {
    path: 'downloads/',
    title: 'Downloads — Spooktacular',
    description:
      'Install Spooktacular with Homebrew or the signed macOS installer. Check your Mac and start your first VM on Apple Silicon.',
  },
} as const
export type SitePage = keyof typeof pages
