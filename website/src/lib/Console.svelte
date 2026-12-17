<script lang="ts">
  import {
    Play,
    RotateCcw,
    CornerDownLeft,
    Terminal,
    ArrowUpRight,
    HelpCircle,
  } from '@lucide/svelte'
  import { Button } from '$lib/components/ui/button'
  import * as InputGroup from '$lib/components/ui/input-group'
  import * as Tabs from '$lib/components/ui/tabs'
  import type { Simulation } from './simulation.svelte'
  import { shellPrompt, testCommand } from './scenario'
  import { guides } from './links'

  let { lab }: { lab: Simulation } = $props()
  let input = $state('')
  let history: string[] = []
  let cursor = 0
  let box: HTMLDivElement
  let field = $state<HTMLInputElement | null>(null)
  const guest = $derived(lab.guests.find((g) => g.name === lab.lastGuest) ?? lab.guests[0])
  const action = $derived(
    guest.state === 'paused' ? 'resume' : guest.state === 'running' ? 'pause' : 'run',
  )
  const examples = $derived([
    'spook exec ' + guest.name + ' -- sw_vers -productVersion',
    testCommand(guest.name),
    'spook exec ' + guest.name + ' -- hostname',
    'spook ' + action + ' ' + guest.name,
    'spook network list',
    'spook ip ' + guest.name,
    'spook ps',
  ])
  $effect(() => {
    // A command from the diagram should update scrollback without moving page focus.
    lab.lines.at(-1)
    box.scrollTop = box.scrollHeight
  })
  function execute(raw: string) {
    const text = raw.trim()
    const command = text.startsWith(shellPrompt) ? text.slice(shellPrompt.length).trim() : text
    if (!command) return
    lab.run(command)
    history = command === 'reset' ? [] : [...history.slice(-39), command]
    cursor = history.length
    input = ''
  }
  function key(e: KeyboardEvent) {
    if (e.ctrlKey && e.key === 'l') {
      e.preventDefault()
      execute('clear')
      return
    }
    if (e.key === 'Escape') {
      input = ''
      cursor = history.length
      return
    }
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      e.preventDefault()
      cursor = Math.min(history.length, Math.max(0, cursor + (e.key === 'ArrowUp' ? -1 : 1)))
      input = history[cursor] ?? ''
    }
  }
</script>

<section
  id="demo"
  class="shell section-pad grid items-center gap-6 lg:grid-cols-[2fr_3fr] lg:gap-16"
  aria-labelledby="console-title"
>
  <div id="network" class="min-w-0">
    <h2 id="console-title" class="section-title">Try the CLI</h2>
    <p class="section-lead mt-4 max-w-md">
      Check which guest runs macOS 27.0, then run the sample Swift tests on <code>build</code>. Try
      a command below or type your own in the browser simulation.
    </p>
    <Tabs.Root bind:value={lab.lastGuest} class="mt-6 gap-3.5">
      <Tabs.List aria-label="Choose example guest" class="h-10">
        {#each lab.guests.slice(0, 2) as g}
          <Tabs.Trigger value={g.name} class="gap-2 px-5 font-mono text-sm">
            <span
              class="size-1.5 rounded-full"
              class:bg-signal={g.state === 'running'}
              class:bg-muted-foreground={g.state !== 'running'}
            ></span>
            {g.name}
          </Tabs.Trigger>
        {/each}
      </Tabs.List>
      {#each lab.guests.slice(0, 2) as g}
        <Tabs.Content value={g.name}>
          <p class="mb-4 font-mono text-xs text-muted-foreground">{g.ip} · {g.state}</p>
          <div class="grid grid-cols-2 gap-1.5" aria-label="Example commands">
            {#each examples as example, i}
              <Button
                variant="outline"
                size="sm"
                class={[
                  'min-h-9 h-auto w-full justify-start whitespace-normal text-left py-2 px-2.5 font-mono text-xs',
                  i < 3 && 'col-span-2',
                ]}
                onclick={() => execute(example)}
              >
                <span class="min-w-0 [overflow-wrap:anywhere]">{example}</span>
                {#if i < 3}<Play
                    class="ml-auto size-3 text-muted-foreground"
                    aria-hidden="true"
                  />{/if}
              </Button>
            {/each}
          </div>
        </Tabs.Content>
      {/each}
    </Tabs.Root>
    <a class="sub-link mt-6" href={guides + 'commands/'}>
      Command reference <ArrowUpRight aria-hidden="true" />
    </a>
  </div>
  <div
    class="min-w-0 overflow-hidden rounded-xl border bg-card shadow-sm"
    role="group"
    aria-label="Interactive terminal demo"
  >
    <div class="flex items-center gap-2.5 border-b bg-muted/40 px-4 py-2">
      <Terminal class="size-4 text-muted-foreground" aria-hidden="true" />
      <span class="font-mono text-xs font-medium">spook</span>
      <span class="text-xs text-muted-foreground">/ Browser simulation</span>
      <div class="ml-auto flex gap-1">
        <Button
          variant="ghost"
          size="icon"
          aria-label="Show demo commands"
          title="Show demo commands"
          onclick={() => execute('help')}
        >
          <HelpCircle />
        </Button>
        <Button
          variant="ghost"
          size="icon"
          aria-label="Reset demo"
          title="Reset demo"
          onclick={() => execute('reset')}
        >
          <RotateCcw />
        </Button>
      </div>
    </div>
    <!-- svelte-ignore a11y_no_noninteractive_tabindex (Scrollable command history needs keyboard access.) -->
    <div
      class="h-56 overflow-auto px-4 py-5 font-mono text-xs leading-6 sm:px-6 sm:text-sm sm:leading-7"
      bind:this={box}
      tabindex="0"
      role="region"
      aria-label="Terminal history"
    >
      {#each lab.lines as line}
        {#if line.type === 'cmd'}
          <div class="mt-3 [overflow-wrap:anywhere] first:mt-0">
            <span class="text-signal select-none" aria-hidden="true">{shellPrompt}</span>
            {line.text}
          </div>
        {:else if line.rows}
          {@const net = line.type === 'network'}
          <div
            class="mt-1 grid w-max min-w-full grid-cols-[auto_auto_auto] gap-x-3 sm:grid-cols-[auto_auto_auto_auto]"
          >
            <span class="text-muted-foreground">NAME</span>
            <span class="hidden text-muted-foreground sm:block">{net ? 'MODE' : 'OS'}</span>
            <span class="text-muted-foreground">{net ? 'SUBNET' : 'STATE'}</span>
            <span class="text-muted-foreground">IP</span>
            {#each line.rows as g}
              <span>{g.name}</span><span class="hidden sm:block">{net ? 'shared' : 'macOS'}</span>
              <span class:text-signal={!net && g.state === 'running'}>
                {net ? g.ip.slice(0, g.ip.lastIndexOf('.')) + '.0/24' : g.state}
              </span>
              <span>{g.ip}</span>
            {/each}
          </div>
        {:else}
          <div class="whitespace-pre-wrap break-words text-muted-foreground">{line.text}</div>
        {/if}
      {/each}
    </div>
    <form
      class="border-t p-3"
      onsubmit={(e) => {
        e.preventDefault()
        execute(input)
        field?.focus({ preventScroll: true })
      }}
    >
      <InputGroup.Root class="h-11 bg-background">
        <InputGroup.Input
          class="font-mono text-base md:text-sm"
          bind:ref={field}
          bind:value={input}
          onkeydown={key}
          autocomplete="off"
          autocapitalize="none"
          spellcheck="false"
          maxlength={96}
          aria-label="Try a simulated spook command"
          placeholder="spook ip dev"
        />
        <InputGroup.Addon class="font-mono text-signal" aria-hidden="true">
          {shellPrompt}
        </InputGroup.Addon>
        <InputGroup.Addon align="inline-end">
          <InputGroup.Button
            type="submit"
            size="icon-sm"
            aria-label="Run demo command"
            disabled={!input.trim()}
          >
            <CornerDownLeft />
          </InputGroup.Button>
        </InputGroup.Addon>
      </InputGroup.Root>
    </form>
    <span class="sr-only" role="status">{lab.feedback}</span>
  </div>
</section>
