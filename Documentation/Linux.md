# Import an ARM64 Linux VM

Start with an installed ARM64 EFI raw disk. The import copies the disk and retains its size, accounts and credentials.

## Prepare the source

Use a trusted image with a working EFI bootloader, DHCP and a way to reach the guest. Shut down the source machine before copying its disk. An installer ISO or compressed archive cannot serve as the installed disk. Budget for a separate copy on the host.

Choose a new VM name, substitute the path to your raw disk and replace `builder` with an existing Linux username. Run this preview as the registered operator.

```sh
image="$HOME/Images/linux-arm64.raw"
spook --dry-run create ci-linux --os linux --image "$image" --user builder
```

The preview checks local arguments and opens the file. Only an actual boot confirms compatibility. The username records an existing login. Manage Linux accounts, public keys and startup scripts in the image or through your own provisioning tools. Omit `--ipsw`, `--disk`, `--offline-keys` and `--user-data`.

## Import and start

Run the following in the same host shell after reviewing the preview.

```sh
spook create ci-linux --os linux --image "$image" --user builder
spook inspect ci-linux
spook run ci-linux
spook ps -a
spook ip ci-linux
```

The address is a reservation. If SSH is enabled in the image, verify the server fingerprint independently and connect with your own client. Check the job through your runner or deployment system. Linux VMs share CPU, memory and storage with macOS guests and do not use the two macOS guest slots.

## Share installation files

For a later boot, [stop the guest](Lifecycle.md) and verify its state first. If the operator and service use the same account, `spook run ci-linux --share /absolute/path/to/installers` exposes a read-only VirtioFS share with the tag `spook`. Use a dedicated operator-owned directory outside the VM library. The guest must support VirtioFS. Supply the flag again on subsequent starts that need the share.

For durable guest writes, use an [independent data volume](Environments.md#keep-data-across-vm-resets). Back it up separately from the boot disk.
