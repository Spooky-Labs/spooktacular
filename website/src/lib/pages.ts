export const pages = {
  home: {
    path: '',
    title: 'Spooktacular — macOS VMs on Apple Silicon',
    description:
      'Create, run, and manage macOS virtual machines on Apple Silicon from the command line. An open-source CLI by Spooky Labs.',
  },
  features: {
    path: 'features/',
    title: 'Features — Spooktacular',
    description:
      'Build on a clean virtual Mac, roll back a toolchain upgrade and reconnect to a remote guest. Try the spook CLI in your browser.',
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
      'Download the signed Spooktacular package for Apple Silicon, verify the checksum and get your first virtual Mac running.',
  },
} as const
export type SitePage = keyof typeof pages
