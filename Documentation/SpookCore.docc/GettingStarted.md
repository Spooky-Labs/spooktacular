# Run your first Mac

Check your host, create a VM, and verify it from a second shell.

## Overview

### Check the host

Use an Apple Silicon Mac running macOS 27 or later with the signed Spooktacular package installed. Run these commands as the operator selected at installation. On EC2, run them on the Mac host.

```shell
spook --version
spook service status
spook doctor
spook ps -a
```

The primary IPv4 interface and its MTU in bytes are informational. Only a missing reading triggers an MTU advisory. Test HTTPS from inside the guest to check outbound access. For EC2 internet traffic through public NAT, check the [AWS MTU guidance](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html). The bundled recipes test HTTPS from the guest before downloading software.

If `doctor` reports a failed check, address its suggested remedy first. An empty inventory on a new installation is expected. If `dev` already exists, choose a different name. Up to two macOS guests can be active at once, including paused guests. Linux guests share host resources.

### Choose what happens at first boot

The walkthrough uses an interactive password login. For a script that runs inside a fresh guest, add `--user-data ./setup.sh` to `create`. For a public key on disk before startup, add `--ssh-key ~/.ssh/id_ed25519.pub --offline-keys`. Both options require host sudo. If you disable Remote Login, omit `--wait` and skip the SSH steps. See <doc:GuestAccess> for complete examples.

### Create and boot

```shell
spook create dev --cpus 4 --memory 8G --user developer
spook run dev --wait
```

Creation can download a large Apple restore image and install macOS. Keep space available for the IPSW, disk, and future writes. At first boot, enter a password for the guest's `developer` account. Save it in your secret manager. `--wait` checks for an SSH greeting. You still need to authenticate.

The service owns the VM. Closing the terminal leaves it running. From a second shell on the host, check its state.

```shell
spook ps
spook inspect dev
spook network list
```

@Image(source: "terminal.svg", alt: "Example spook ps output. The running guests build and dev have different reserved IP addresses.")

The actual subnet depends on routes and existing reservations. A reserved address can appear before the guest has configured its network.

### Connect and finish

Run `spook ssh dev` in an interactive terminal. Verify the guest fingerprint before accepting the first host key. Enter the guest password if prompted. Inside the VM, run `sw_vers`, then `exit`. For unattended login, first verify the host key and configure key-based authentication. See <doc:GuestAccess> for the complete workflow.

Back on the host, use `spook stop dev`, then `spook ps -a`. If macOS is waiting for confirmation, read <doc:Lifecycle> before taking further action.

> Important: A stopped VM keeps its disk unless you created it as ephemeral. Check <doc:Storage> before deleting anything.
