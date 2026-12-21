# Check a virtual Mac before a build

Run these read-only checks from the physical Mac. On EC2, use a shell on the instance. Substitute your VM name for `dev`.

## Check the host

![The service owns the VM after a start request. This exercise only checks state.](../docs/assets/run.svg)

```sh
spook --version
spook service status
spook doctor
spook ps -a
```

Confirm the client and daemon versions match. If the service is offline, check the registered account and [installation](Installation.md) before diagnosing a guest. An empty inventory means you need to [create a VM](GettingStarted.md) or select a different host.

## Find the guest address

```sh
spook inspect dev
spook ip dev
```

Check the machine state first. A stopped machine can still have a reserved address. If a runner must accept a build, check registration in your CI system. For an interactive session, [verify the guest host key](GuestAccess.md) with your own client.

![Read the guest reservation from the service and manage any login separately.](../docs/assets/access.svg)

## Check Your Understanding

What does a successful `spook ip dev` tell you? Open an answer to check it.

<details><summary>The guest has finished its first-boot script.</summary>
Check the script result or a workload callback. An address says nothing about script completion.
</details>

<details><summary>The host reserved this address for the VM.</summary>
<strong>Correct</strong> The reservation can outlive a running VM session.
</details>

<details><summary>Remote Login is ready.</summary>
A VM can have an address with Remote Login disabled. Check the service you actually need.
</details>
