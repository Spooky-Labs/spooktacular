<script lang="ts">
  import { Pencil } from '@lucide/svelte'
  import { Button, buttonVariants } from '$lib/components/ui/button'
  import { Input } from '$lib/components/ui/input'
  import * as Field from '$lib/components/ui/field'
  import * as Popover from '$lib/components/ui/popover'

  let {
    name,
    ip,
    disk,
    otherIP,
    save,
  }: {
    name: string
    ip: string
    disk: number
    otherIP: string
    save: (address: string, capacity: number) => void
  } = $props()

  let address = $state('')
  let capacity = $state('')
  let open = $state(false)

  // Match the pools in Virtualization/Network.swift and Machine.ip's .10 reservation.
  function validateIP(value: string) {
    if (value === otherIP) return 'The other VM already uses this subnet.'
    const match = /^(192\.168|172\.30|10\.231)\.([1-9]\d{1,2})\.10$/.exec(value)
    if (!match || Number(match[2]) < 64 || Number(match[2]) > 254)
      return 'Use 192.168, 172.30 or 10.231, then 64–254 and .10. For example, 10.231.80.10.'
    return ''
  }

  const ipError = $derived(validateIP(address.trim()))
  const diskError = $derived(
    !/^[1-9]\d{0,3}$/.test(capacity)
      ? 'Enter a whole number from 1 to 9999 GiB for this preview.'
      : '',
  )
  function edit(next: boolean) {
    if (next) {
      address = ip
      capacity = String(disk)
    }
    open = next
  }
</script>

<Popover.Root {open} onOpenChange={edit}>
  <Popover.Trigger
    class={buttonVariants({ variant: 'outline' })}
    aria-label={'Edit ' + name + ' preview'}
  >
    <span class="size-1.5 rounded-full bg-signal"></span>{name}<Pencil data-icon="inline-end" />
  </Popover.Trigger>
  <Popover.Content
    aria-label={'Edit ' + name + ' preview'}
    sideOffset={10}
    collisionPadding={12}
    class="w-[min(20rem,calc(100vw-1.5rem))] max-h-[var(--bits-popover-content-available-height)] overflow-y-auto"
  >
    <Popover.Header>
      <Popover.Title>Preview {name}</Popover.Title>
      <Popover.Description>
        Spooktacular assigns real IPs automatically. Each VM gets a separate /24 subnet.
      </Popover.Description>
    </Popover.Header>
    <form
      onsubmit={(event) => {
        event.preventDefault()
        if (ipError || diskError) return
        save(address.trim(), Number(capacity))
        open = false
      }}
    >
      <Field.Group>
        <Field.Field data-invalid={ipError ? true : undefined}>
          <Field.Label for={name + '-ip'}>Example IP address</Field.Label>
          <Input
            id={name + '-ip'}
            autocomplete="off"
            bind:value={address}
            aria-invalid={!!ipError}
            aria-describedby={ipError ? name + '-ip-error' : undefined}
          />
          {#if ipError}<Field.Error id={name + '-ip-error'}>{ipError}</Field.Error>{/if}
        </Field.Field>
        <Field.Field data-invalid={diskError ? true : undefined}>
          <Field.Label for={name + '-disk'}>Disk capacity (GiB)</Field.Label>
          <Input
            id={name + '-disk'}
            inputmode="numeric"
            autocomplete="off"
            bind:value={capacity}
            aria-invalid={!!diskError}
            aria-describedby={diskError ? name + '-disk-error' : undefined}
          />
          {#if diskError}<Field.Error id={name + '-disk-error'}>{diskError}</Field.Error>{/if}
        </Field.Field>
        <div class="flex justify-end gap-2">
          <Button type="button" variant="outline" onclick={() => (open = false)}>Cancel</Button>
          <Button type="submit" disabled={!!ipError || !!diskError}>Update preview</Button>
        </div>
      </Field.Group>
    </form>
  </Popover.Content>
</Popover.Root>
