# Run your first Mac

Check your host, create a VM, and verify it from a second shell.

## Check the host

Use an Apple Silicon Mac running macOS 27 or later with the signed Spooktacular package installed. Run these commands as the operator selected at installation. On EC2, run them on the Mac host.

```shell
spook --version
spook service status
spook doctor
spook ps -a
```

The primary IPv4 interface and its MTU in bytes are informational. Only a missing reading triggers an MTU advisory. Test HTTPS from inside the guest to check outbound access. For EC2 internet traffic through public NAT, check the [AWS MTU guidance](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html). The runner examples retry transient network failures and verify each download.

If `doctor` reports a failed check, address its suggested remedy first. An empty inventory on a new installation is expected. If `dev` already exists, choose a different name. Up to two macOS guests can be active at once, including paused guests. To use an existing ARM64 EFI disk, [import a Linux guest](Linux.md).

## Choose what happens at first boot

The walkthrough uses an interactive password login. For a script that runs inside a fresh guest, add `--user-data ./setup.sh` to `create`. For a public key on disk before startup, add `--ssh-key ~/.ssh/id_ed25519.pub --offline-keys`. Both options require host sudo. If you disable Remote Login, skip the SSH steps. See [Connect from CI or an EC2 Mac](GuestAccess.md) for complete examples.

## Create and boot

```shell
spook create dev --cpus 4 --memory 8G --user developer
spook run dev
```

Creation can download a large Apple restore image and install macOS. Keep space available for the IPSW, disk, and future writes. At first boot, enter a password for the guest's `developer` account. Save it in your secret manager. Startup can finish while macOS is still configuring the account and network.

The service owns the VM. Closing the terminal leaves it running. From a second shell on the host, check its state.

```shell
spook ps
spook inspect dev
spook network list
```

![Example spook ps output. The running guests build and dev have different reserved IP addresses.](../Assets/terminal.svg)

The default shared subnet depends on routes and existing reservations. See [guest networking](GuestAccess.md#choose-a-guest-network) for other modes. A reserved address can appear before the guest has configured its network.

## Connect and finish

Once Remote Login is ready, use your own SSH client on the host. Run `ssh "developer@$(spook ip dev)"`. Verify the guest fingerprint through an independent trusted channel before accepting the first host key. The [preflight exercise](FirstSession.md) explains what you can verify from the host alone. Enter the guest password if prompted. Inside the VM, run `sw_vers`, then `exit`. For unattended login, first verify the host key and configure key-based authentication. See [Connect from CI or an EC2 Mac](GuestAccess.md) for the complete workflow.

Back on the host, use `spook stop dev`, then `spook ps -a`. If macOS is waiting for confirmation, read [Stop and restart a guest safely](Lifecycle.md) before taking further action.

A stopped VM keeps its disk unless you created it as ephemeral. Check [Choose a snapshot or a template](Storage.md) before deleting anything.
