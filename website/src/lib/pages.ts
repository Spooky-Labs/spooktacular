export const pages = {
  home: {
    path: '',
    title: 'Spooktacular — macOS VMs on Apple Silicon',
    description:
      'Run macOS VMs on Apple Silicon or EC2 Mac. Install a public key or a first-boot script on the guest disk from the command line.',
  },
  features: {
    path: 'features/',
    title: 'Features — Spooktacular',
    description:
      'Prepare a guest before boot, build on a clean virtual Mac, roll back a toolchain upgrade and reconnect to a remote guest. Explore examples for macOS and EC2 Mac.',
  },
  roadmap: {
    path: 'roadmap/',
    title: 'Roadmap — Spooktacular',
    description: 'Follow Spooktacular development priorities and progress on macOS VM storage, CI, networking and EC2 Mac operations.',
  },
  changelog: {
    path: 'changelog/',
    title: 'Changelog — Spooktacular',
    description: 'Read Spooktacular release notes, upgrade instructions and changes to the spook CLI from GitHub Releases.',
  },
  press: {
    path: 'press/',
    title: 'Press kit — Spooktacular',
    description: 'Download Spooktacular and Spooky Labs logos, product images, brand guidelines and a short introduction for articles and talks.',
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
