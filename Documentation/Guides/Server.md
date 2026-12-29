# Set up Spooktacular Server

Connect one Mac, confirm its inventory in Desktop and decide which VMs the server may start. The public Mac package includes the connector. Running Server and Desktop requires private preview access.

## Choose a starting point

- **One Mac.** [Install Spooktacular](Installation.md) and work locally. No server, enrollment or device token is required.
- **Explore the app.** [Run Desktop in demo mode](Desktop.md) with sample Macs. You can leave your hosts untouched.
- **Connect real Macs.** Use Server v0.2.0 with Spooktacular v0.10.0 on each host and Desktop v1.0.0-beta.2. Preview members can download [Server for Linux amd64 or arm64](https://github.com/Spooky-Labs/spooktacular-server/releases/tag/v0.2.0). Check the archive against the release’s SHA256SUMS before extracting it.

The Mac opens an outbound gRPC stream to Server using mutual TLS. The connector talks to the Mac’s local `spookd` over authenticated XPC. Desktop opens a separate gRPC connection to Server. No guest SSH credentials are involved.

## Prepare a private server

Use one active server on a trusted network. Choose a private DNS name reachable from the Macs and devices. The examples use `control.example.org` at `10.0.0.5`. Substitute your own name and private interface address. Limit the host port to enrolled Macs and the Desktop port to trusted devices or your VPN.

1. Create a private working directory for the server account. Inside it, create `server/hosts/` and a writable `run/` directory for the administrative socket. Restrict both trees to the server account.
2. Use your private certificate authority to issue a server certificate with the endpoint’s DNS name and server authentication usage. Place `server.pem`, `server.key` and `ca.pem` in `server/`. Protect private keys with mode 0600. Keep the CA signing key offline.
3. On the first Mac, generate a separate key and request a client certificate with client authentication usage and a single lowercase DNS name such as `mac-one`. Use a unique identity per Mac. Use leaf certificates signed directly by the trusted CA.
4. As the [registered Mac operator](Installation.md), put `host.pem`, `host.key` and `ca.pem` in `~/.spook-server/`. Set the directory mode to 0700 and key mode to 0600. Leave out `profiles.json` for now. This lets Server read inventory and pause scheduling without permission to start VMs.

Verify the Mac’s public certificate through an independent channel. Copy only that certificate to the server working directory as `mac-one.pem`. Pin it under the matching DNS name.

```sh
openssl x509 -in mac-one.pem -outform DER -out mac-one.der &&
  openssl dgst -sha256 -r mac-one.der | cut -d' ' -f1 > server/hosts/mac-one.sha256
```

Save this as `server.json` in the working directory. Add the optional Desktop settings below before starting if you plan to use the app.

```json
{
  "Listen": "10.0.0.5:7443",
  "Directory": "./server",
  "Socket": "./run/server.sock"
}
```

Run `./spooktacular-server -config server.json` from that directory with the extracted binary. The minimal configuration keeps reservations in memory. A restart loses them, even if guests keep running. Before assigning work that has to survive a restart, configure PostgreSQL. Preview members can follow the [database guide](https://github.com/Spooky-Labs/spooktacular-server/blob/v0.2.0/deploy/README.md) for a local sidecar, RDS or Aurora with IAM, or Cloud SQL through its Auth Proxy.

## Enable Desktop access

Leave out `Desktop` to keep the listener disabled. To try it, issue one **viewer** token per device. Anyone with that token can see every reporting Mac on this server. Create a new token filename for each device and run the commands in a private directory.

```sh
umask 077
openssl rand -hex 32 > phone.token
tr -d '\n' < phone.token | openssl dgst -sha256 -r | cut -d' ' -f1 >> desktop.sha256
```

Put the digest list in a protected file readable only by the server account. Merge this top-level field into `server.json`, keeping the host settings above. Restart the idle test server to load configuration changes.

```json
{
  "Desktop": {
    "Listen": "10.0.0.5:9443",
    "TokenHashesFile": "/etc/spooktacular/desktop.sha256"
  }
}
```

Allow HTTP/2 and TLS 1.3. Preserve gRPC streams and authorization metadata through any proxy. The device must trust the server certificate and use its matching DNS name. Deliver the original token securely to that device and remove the plaintext copy after enrollment. Keep host keys off the device.

**Operator access** applies to the whole server. Issue a different token and put its digest in a separate mode 0600 file. Set `OperatorTokenHashesFile` to its absolute path inside `Desktop`. Operators can pause scheduling, run approved workloads and stop eligible instances, including another operator’s workloads. If a token appears in both lists it gets viewer access only.

## Verify the connection

Run these commands on the Mac as the operator. Leave the last command running.

```sh
spook service status
spook ps -a
spook connect https://control.example.org:7443
```

In a second terminal, run `spook connect status --json`. Confirm the connection is active. [Connect Desktop](Desktop.md) on port 9443 and compare the VM names and states with `spook ps -a`. No launch profiles should be offered yet.

For startup at boot, stop the foreground connector with Control-C first. Run the following as the operator. Approve the administrator prompt to register the launchd job. The connector runs as the operator.

```sh
spook connect install https://control.example.org:7443
spook connect status
```

After an idle reboot, check that reports resume. Follow [Launch templates](LaunchTemplates.md) to allow specific workloads, or use the [Server test checklist](../Testing/ServerTesting.md) to check reconnects, access and recovery.

## Disconnect or revoke access

Pause scheduling and wait for active work to finish before changing servers. Run `spook connect uninstall` to remove automatic startup. This keeps enrollment and the local journal. Remove the Mac’s pin on Server to revoke the connection. Renew a certificate and its pin together.

To revoke a device, remove its digest from both role lists and atomically replace the files. Confirm that Desktop clears the inventory. Removing a server in the app only changes that device.
