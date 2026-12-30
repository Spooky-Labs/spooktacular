<script lang="ts">
  import * as Accordion from '$lib/components/ui/accordion'
  import { ArrowRight } from '@lucide/svelte'
  import { docs, guides } from './links'
  const questions = [
    [
      'Do I need Server to manage more than one Mac?',
      'You can run the CLI on each Mac and share a VM template through an OCI registry. The optional Server preview coordinates placement across hosts. The Desktop preview gives viewers and operators one place to inspect those Macs.',
      'Connect your first Mac',
      'server/',
    ],
    [
      'Is a launch template a disk image?',
      'A launch template is a YAML or TOML request for disposable VMs. Each entry names a profile approved on the Mac, the number of guests and their resources. The profile points to the local VM template that supplies the disk.',
      'Preview a launch',
      'launchtemplates/',
    ],
    [
      'What runs on the host?',
      'The spook CLI talks to spookd over local XPC. The daemon runs as a non-root user under launchd and manages guests through Apple’s Virtualization framework. A signed writer uses sudo only for offline file placement. You manage remote sessions with your own client.',
      'Host architecture',
      'architecture/',
    ],
    [
      'Do I need SSH to run a first-boot script?',
      'No. Use --user-data with --no-remote-login on a fresh macOS guest. The guest runs the script once after the account and home directory exist. Have the script report completion if you need to monitor it remotely.',
      'First-boot scripts on EC2 Mac',
      'aws/',
    ],
    [
      'How many VMs can I run?',
      'You can have two active macOS guests per host. Paused macOS guests still count. You can also run ARM64 Linux guests as host resources allow.',
      'Managing guests',
      'gettingstarted/',
    ],
    [
      'Can I run this on an EC2 Mac?',
      'Yes. Start with the root EBS volume on an Apple Silicon EC2 Mac running macOS 27 or later. Check guest HTTPS before installing a runner and verify service access before using additional volumes.',
      'Deploy on AWS',
      'aws/',
    ],
    [
      'Are guests isolated from each other?',
      'Shared networking gives each guest its own NAT subnet. The host or a VPN can still route traffic. Use a private group for trusted peers, restrict traffic to approved endpoints or leave the guest offline.',
      'Choose a guest network',
      'guestaccess/#choose-a-guest-network',
    ],
    [
      'Should I use a snapshot or a template?',
      'Use a snapshot to roll back the same stopped VM. Use a template to create independent guests. Remove secrets before capturing a base image and rotate cloned host keys before use.',
      'Storage and templates',
      'storage/',
    ],
    [
      'What happens when I stop a guest?',
      'By default, spook requests a native shutdown and waits up to 120 seconds. If macOS is waiting for confirmation, the command can time out with the guest still running.',
      'Shutdown behavior',
      'lifecycle/',
    ],
  ]
</script>

<section
  class="shell section-pad grid items-start gap-8 lg:grid-cols-[2fr_3fr] lg:gap-16"
  aria-labelledby="faq-title"
>
  <div>
    <h2 class="section-title" id="faq-title">Operational details</h2>
    <a class="sub-link mt-5" href={docs}>Read docs <ArrowRight aria-hidden="true" /></a>
  </div>
  <Accordion.Root type="single" class="min-w-0 lg:-mt-3">
    {#each questions as [question, answer, label, path]}
      <Accordion.Item value={question}>
        <Accordion.Trigger class="py-5 text-base">{question}</Accordion.Trigger>
        <Accordion.Content class="pb-6">
          <p class="text-base leading-relaxed text-muted-foreground">{answer}</p>
          <a class="sub-link mt-4" href={guides + path}>
            {label}<ArrowRight aria-hidden="true" />
          </a>
        </Accordion.Content>
      </Accordion.Item>
    {/each}
  </Accordion.Root>
</section>
