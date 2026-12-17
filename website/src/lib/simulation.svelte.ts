import { versions, testArgs, testOutput } from './scenario'
export type Guest = {
  name: string
  ip: string
  state: 'running' | 'paused' | 'stopped'
}

export type Line = {
  type: 'cmd' | 'done' | 'error' | 'text' | 'table' | 'network'
  text: string
  rows?: Guest[]
}

// These are the guests in the CI walkthrough.
function initialGuests(): Guest[] {
  return [
    { name: 'dev', ip: '192.168.65.10', state: 'running' },
    { name: 'build', ip: '192.168.64.10', state: 'running' },
  ]
}

function initialLines(): Line[] {
  return [
    { type: 'cmd', text: 'spook ps' },
    { type: 'table', text: '', rows: initialGuests() },
  ]
}

const help = [
  'Demo commands · try dev or build',
  'spook ps [-a]    spook network list',
  'spook ip NAME    spook create NAME',
  'spook run NAME   spook stop NAME',
  'spook pause NAME   spook resume NAME',
  'spook exec NAME -- hostname',
  'spook exec NAME -- sw_vers [-productVersion]',
  'spook exec NAME ' + testArgs,
  'clear · reset · boo',
].join('\n')

// Each console owns its state. Only the commands below have simulated effects.
export class Simulation {
  guests = $state<Guest[]>(initialGuests())
  lines = $state<Line[]>(initialLines())
  feedback = $state('')
  lastGuest = $state('dev')

  reset(): void {
    this.guests = initialGuests()
    this.lines = initialLines()
    this.lastGuest = 'dev'
    this.feedback = 'Demo reset.'
  }

  run(raw: string): void {
    const input = raw.trim().replace(/[ \t]+/g, ' ')
    if (!input) return
    const command = input.replace(/^spook(?: |$)/, '')
    if (command === 'reset') return this.reset()
    if (command === 'clear') {
      this.lines = []
      this.feedback = 'Cleared.'
      return
    }

    // Keep command/result pairs together and retain no live guest references in the transcript.
    const reply = (text: string, type: Line['type'] = 'text', rows?: Guest[]) => {
      const line: Line = { type, text }
      if (rows) line.rows = rows.map((guest) => ({ ...guest }))
      this.lines.push({ type: 'cmd', text: input.slice(0, 256) }, line)
      if (this.lines.length > 60) this.lines.splice(0, this.lines.length - 60)
      this.feedback = rows
        ? rows.map((g) => g.name + ' ' + (type === 'network' ? g.ip : g.state)).join(', ')
        : text
    }
    const error = (text: string) => reply(text, 'error')
    const unknown = () => error('Unknown demo command. Type help for examples.')

    if (input.length > 256 || /[\r\n]/.test(input)) return unknown()
    if (!command || command === 'help' || command === '--help' || command === '-h')
      return reply(help)
    if (command === 'boo') return reply('✦ Double agents! ✦ Guest states unchanged.', 'done')
    if (command === 'network list') return reply('', 'network', this.guests)
    if (command === 'ps' || command === 'ps -a' || command === 'ps --all') {
      const rows = this.guests.filter((g) => command !== 'ps' || g.state !== 'stopped')
      if (!rows.length) return reply('No active guests. Try spook ps -a.')
      return reply('', 'table', rows)
    }

    const [verb, name, ...args] = command.split(' ')
    if (!['create', 'run', 'pause', 'resume', 'stop', 'ip', 'exec'].includes(verb)) return unknown()
    if (!name || !/^[a-z][a-z0-9_-]{0,19}$/.test(name))
      return error('Use a short VM name, e.g. dev.')
    if (verb === 'exec') {
      if (
        ![testArgs, '-- hostname', '-- sw_vers', '-- sw_vers -productVersion'].includes(
          args.join(' '),
        )
      )
        return error('Try spook exec ' + name + ' -- hostname or -- sw_vers.')
    } else if (args.length && !(verb === 'run' && args.length === 1 && args[0] === '--wait')) {
      return unknown()
    }

    const guest = this.guests.find((g) => g.name === name)
    if (verb === 'create') {
      if (guest) return error(name + ' already exists.')
      if (this.guests.length >= 8) return error('Eight guests in this demo. Reset to start over.')
      this.guests.push({ name, ip: `192.168.${64 + this.guests.length}.10`, state: 'stopped' })
      return reply('Created ' + name, 'done')
    }
    if (!guest) return error('Unknown VM. Try spook create ' + name + '.')
    if (name === 'dev' || name === 'build') this.lastGuest = name
    if (verb === 'ip') return reply(guest.ip)
    if (verb === 'run' && guest.state === 'stopped') {
      // A paused guest retains its memory and occupies one of the two active slots.
      if (this.guests.filter((g) => g.state !== 'stopped').length >= 2)
        return error('Two virtual Macs are already active. Stop one first.')
      guest.state = 'running'
      return reply(`Started ${name} (${guest.ip})`, 'done')
    }
    if (verb === 'resume' && guest.state === 'paused') {
      guest.state = 'running'
      return reply('Resumed ' + name + '.', 'done')
    }
    if (guest.state === 'paused') return error(`${name} is paused. Run spook resume ${name} first.`)
    if (guest.state === 'stopped') return error(`${name} is stopped. Run spook run ${name} first.`)
    if (verb === 'pause') {
      guest.state = 'paused'
      return reply('Paused ' + name + '.', 'done')
    }
    if (verb === 'stop') {
      guest.state = 'stopped'
      return reply('Stopped ' + name + '.', 'done')
    }
    if (verb === 'exec') {
      if (args[1] === 'hostname') return reply(name + '.local')
      if (args.join(' ') === testArgs) {
        if (name !== 'build' && name !== 'dev')
          return error('The sample app is installed on dev and build.')
        return reply(testOutput, 'done')
      }
      const version = name === 'build' ? versions.build : versions.dev
      return reply(
        args[2] ? version : 'ProductName: macOS\nProductVersion: ' + version + ' (simulated)',
      )
    }
    return error(name + ' is already running.')
  }
}
