# Test Spooktacular Server

Connect one Mac to a local instance of Spooktacular Server, check its inventory, then revoke and restore the connection. You can run the first test without installing Spooktacular or starting a VM.

**Preview access.** These commands use the private Spooktacular Server repository. The standalone host CLI in this checkout does not include `spook connect` or the test scripts. If you only have the released CLI, use the [EC2 Mac release checklist](EC2Retest.md).

## Run the local suite

Use an Apple Silicon Mac with macOS 27 or later, Xcode and Swift 6.2 or later. Install Go 1.27.5, Buf, OpenSSL 3 or later, jq, curl and PostgreSQL command-line tools. Run as a regular user. The first build needs internet access to fetch dependencies.

With preview access, clone the server repository and enter its root directory. It contains `go.mod`, `Package.swift` and `test/check.sh`. Keep this working directory for the examples below.

```shell
git clone https://github.com/Spooky-Labs/spooktacular-server.git
cd spooktacular-server
command -v swift go buf openssl jq curl initdb pg_ctl
openssl version
sh test/check.sh
```

The suite starts a temporary PostgreSQL database on a private Unix socket. A Swift companion connects to the Go server over loopback using mutual TLS. A simulated guest lets you test start and stop without a GitHub App, AWS account or Kubernetes cluster.

After the first successful build, repeat just the connection and guest test with the following command.

```shell
sh test/integration.sh
```

Look for all four confirmations and a zero exit status.

```text
Authenticated inventory received
Drain confirmed
Simulated persistent VM lifecycle confirmed
Revocation and reconnect confirmed
```

The server receives inventory, pauses new assignments and resumes them, then starts and stops the simulated VM. Removing the test certificate pin disconnects the Mac. Restoring the pin lets it reconnect. The script stops both processes and removes the temporary credentials on exit.

## Read inventory from an installed Mac

This optional check uses `/usr/local/bin/spook`. Run it as the registered operator of the installed service. If the service is offline, follow [Installation](../Guides/Installation.md) before continuing.

```shell
/usr/local/bin/spook service status
/usr/local/bin/spook ps -a
sh test/integration.sh --inventory
```

Expect inventory, drain and reconnect confirmations. The simulated lifecycle line disappears. Drain applies only to the temporary companion. The test reads service status and VM inventory without starting, stopping or deleting guests.

## Exercise the preview CLI

If you have the signed preview CLI, put its matching `spook-connect` companion beside it. Set the path below to the preview executable. Leave the installed CLI and daemon in place.

```shell
preview="/absolute/path/to/server-preview/spook"
"$preview" connect --help
sh test/integration.sh --cli "$preview"
```

This runs the same inventory check through `spook connect`. The script supplies a temporary endpoint and enrollment directory. A successful check confirms that the CLI launches its companion and reaches the local server. Managing real VMs requires a matching preview daemon.

## Diagnose a failed check

- **Missing command.** Check that every tool in the first command resolves in the same shell. If `openssl version` reports LibreSSL, put OpenSSL 3 or later first on your PATH.
- **Missing server or companion.** Run the full suite from the server checkout. The shorter checks reuse the binaries it builds.
- **Unknown connect command.** Check the path to the preview CLI. The installed release can still run the inventory check with `--inventory`.
- **No inventory.** For either installed-service check, confirm that the operator can run `spook service status --json` and `spook ps -a --json`. For the simulation, check the test output for a failed build or certificate error.
- **No reconnect.** Keep certificate verification enabled. Check the Mac's clock and rerun the short test with fresh temporary credentials.

## Plan a live pilot

Record the installed CLI and daemon versions, companion commit and server commit separately. Run the [single-host checks](EC2Retest.md) first. A simulated start says nothing about guest provisioning or runner registration on the target Mac.

Use the enrollment and profile examples in the server README. The Virtual Kubelet provider has its own private checkout at `Spooky-Labs/spooktacular-kubelet`. Start with one isolated Mac, a private network, a dedicated test database and a single available guest slot. Keep the certificate authority key offline. Verify the host certificate fingerprint before enrolling it. Use separate trials for each integration.

- **EC2 Mac.** Follow [Deploy on AWS EC2 Mac](../Guides/AWS.md) and start with the default library on the root volume. Record the initial inventory. Create a disposable clone from an unbooted template, confirm its UUID differs from the source, then discard only the clone. Verify the template and other guests remain intact.
- **GitHub Actions.** Restrict the runner group to a trusted private test repository. Keep the GitHub App key on the server. Dispatch one manual workflow with `permissions: {}`, the test scale set name as `runs-on`, and a single `sw_vers` step. Confirm one just-in-time registration, one completed job and removal of the runner and disposable VM.
- **Virtual Kubelet.** Use a dedicated test cluster. Submit one Pod matching the approved VM profile. Verify that its reservation matches the guest UUID before deleting the Pod. Confirm the guest disappears from inventory. The image selects a profile. Spooktacular Server does not pull or run a container image on the Mac.

If the connection drops during a launch, check the guest and any runner registration before retrying. Stopping Spooktacular Server leaves running guests in place. After the trial, revoke test access and review any remaining cloud resources.

## Report a failure

Include the preview revision, macOS and tool versions, test mode, last successful step and a redacted error message. Distinguish a simulation from a live guest. Omit keys, enrollment files, runner configuration, host identifiers and raw logs. Report suspected vulnerabilities through the [private security channel](https://github.com/Spooky-Labs/spooktacular/security/policy).
