import {
  Server,
  Monitor,
  Layers3,
  BookOpen,
  Cloud,
  Gauge,
  Download,
  Braces,
  Terminal,
  GraduationCap,
  KeyRound,
  Workflow,
} from '@lucide/svelte'

import { pages } from './pages'
import type { installer } from './release.mjs'
export { repository } from './release.mjs'
export type Release = ReturnType<typeof installer>
export const home = import.meta.env.BASE_URL
export const features = home + pages.features.path
export const server = home + pages.server.path
export const desktop = home + pages.desktop.path
export const downloads = home + pages.downloads.path
export const roadmap = home + pages.roadmap.path
export const changelog = home + pages.changelog.path
export const press = home + pages.press.path
export const license = home + pages.license.path
export const docs = import.meta.env.BASE_URL + 'docs/'
export const guides = docs + 'documentation/spooktacular/'
export const installation = guides + 'installation/'
export const links = [
  {
    title: 'Documentation',
    url: docs,
    note: 'Guides, operations and Swift internals',
    icon: BookOpen,
  },
  {
    title: 'Installation',
    url: installation,
    note: 'Homebrew, package setup and upgrades',
    icon: Download,
  },
  {
    title: 'First virtual Mac',
    url: guides + 'gettingstarted/',
    note: 'Create, boot, and connect to a guest',
    icon: Workflow,
  },
  {
    title: 'Command reference',
    url: guides + 'commands/',
    note: 'Commands, options, and defaults',
    icon: Terminal,
  },
  {
    title: 'Deploy on AWS',
    url: guides + 'aws/',
    note: 'EC2 Mac, EBS and storage permissions',
    icon: Cloud,
  },
  {
    title: 'OCI registry',
    url: guides + 'registry/',
    note: 'Share a template between Macs',
    icon: Layers3,
  },
  { title: 'Server setup', url: guides + 'server/', note: 'Enroll your first Mac', icon: Server },
  {
    title: 'Desktop guide',
    url: guides + 'desktop/',
    note: 'Connect a viewer or operator',
    icon: Monitor,
  },
  {
    title: 'Benchmarking',
    url: guides + 'benchmarking/',
    note: 'Compare CPU and EBS on EC2 Mac',
    icon: Gauge,
  },
  {
    title: 'SSH and CI',
    url: guides + 'guestaccess/',
    note: 'Guest login and automation',
    icon: KeyRound,
  },
  {
    title: 'Interactive tutorial',
    url: docs + 'tutorials/spooktacular/',
    note: 'Check a VM before a build',
    icon: GraduationCap,
  },
  {
    title: 'Implementation',
    url: docs + 'documentation/spookcore/cli/',
    note: 'Explore the CLI implementation',
    icon: Braces,
  },
]
