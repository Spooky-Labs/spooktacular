# Set up Spooktacular Server

Connect one Mac, confirm its inventory in Desktop and decide which VMs the server may start. The public Mac package includes the connector.

## Choose a starting point

- **One Mac.** [Install Spooktacular](Installation.md) and work locally. No server, enrollment or device token is required.
- **Explore the app.** [Run Desktop in demo mode](Desktop.md) with sample Macs. You can leave your hosts untouched.
- **Connect real Macs.** Use Server v0.3.0 with Spooktacular v0.11.1 on each host and [Desktop for Mac](https://spooktacular.io/desktop/) 1.0 Beta 5. For an upgrade, drain the Macs and back up PostgreSQL, then update Server before the connectors and Desktop. Download the Server container on a Linux arm64 or amd64 system with Docker. Pulling the public image requires no account.

```sh
docker pull ghcr.io/spooky-labs/spooktacular-server:v0.3.0
```

Check the reported multi-platform digest against `sha256:41cd5afd92e5b9540386f071642849aceb8a3ef259ee92db40db3bfeb778905d`. To pin this build, replace `:v0.3.0` with `@sha256:41cd5afd92e5b9540386f071642849aceb8a3ef259ee92db40db3bfeb778905d` in both Docker commands.

The Mac opens an outbound gRPC stream to Server using mutual TLS. The connector talks to the Mac’s local `spookd` over authenticated XPC. Desktop opens a separate gRPC connection to Server. No guest SSH credentials are involved.

## Prepare a private server

Use one active server on a trusted network. Choose a private DNS name reachable from the Macs and devices. The examples use `control.example.org` at `10.0.0.5`. Substitute your own name and private interface address. Limit the host port to enrolled Macs and the Desktop port to trusted devices or your VPN.

1. Create a private working directory for the server account. As that non-root user, run `umask 077` and then `mkdir -p config/hosts` there. Only the contents of `config/` will be mounted in the container.
2. Use your private certificate authority to issue a server certificate with the endpoint’s DNS name and server authentication usage. Place `server.pem`, `server.key` and `ca.pem` in `config/`. Protect private keys with mode 0600. Keep the CA signing key offline.
3. On the first Mac, generate a separate key and request a client certificate with client authentication usage and a single lowercase DNS name such as `mac-one`. Use a unique identity per Mac. Use leaf certificates signed directly by the trusted CA.
4. As the [registered Mac operator](Installation.md), put `host.pem`, `host.key` and `ca.pem` in `~/.spook-server/`. Set the directory mode to 0700 and key mode to 0600. Leave out `profiles.json` for now. This lets Server read inventory and pause scheduling without permission to start VMs.

Verify the Mac’s public certificate through an independent channel. Copy only that certificate to the server working directory as `mac-one.pem`. Pin it under the matching DNS name.

```sh
openssl x509 -in mac-one.pem -outform DER -out mac-one.der &&
  openssl dgst -sha256 -r mac-one.der | cut -d' ' -f1 > config/hosts/mac-one.sha256
```

Save this as `config/server.json` in the working directory. Add the optional Desktop settings below before starting if you plan to use the app.

```json
{
  "Listen": ":7443",
  "Directory": "/config",
  "Socket": "/run/spook/server.sock"
}
```

## Enable Desktop access

Leave out `Desktop` to keep the listener disabled. To try it, issue one **viewer** token per device. Anyone with that token can see every reporting Mac on this server. Create a new token filename for each device and run the commands in a private directory.

```sh
umask 077
openssl rand -hex 32 > viewer.token
tr -d '\n' < viewer.token | openssl dgst -sha256 -r | cut -d' ' -f1 >> config/desktop.sha256
```

Put the digest list in a protected file readable only by the server account. Merge this top-level field into `config/server.json`, keeping the host settings above. Restart the idle test server to load configuration changes.

```json
{
  "Desktop": {
    "Listen": ":9443",
    "TokenHashesFile": "/config/desktop.sha256"
  }
}
```

Allow HTTP/2 and TLS 1.3. Preserve gRPC streams and authorization metadata through any proxy. The device must trust the server certificate and use its matching DNS name. Deliver the original token securely to that device and remove the plaintext copy after enrollment. Keep host keys off the device.

**Operator access** applies to the whole server. Issue a different token and put its digest in a separate mode 0600 file. Set `OperatorTokenHashesFile` to its absolute path inside `Desktop`. Operators can pause scheduling, run approved workloads and stop eligible instances, including another operator’s workloads. If a token appears in both lists it gets viewer access only.

## Reserve Macs for a workload

To keep a CI Mac out of general placement, add a top-level `Hosts` object to the configuration before startup. Use each Mac’s pinned identity. This example reserves one Mac for the runner pilot and assigns another to a pool named `tools`.

```json
{
  "Hosts": {
    "mac-ci": {"Kind": "runner"},
    "mac-one": {"Pool": "tools", "Labels": {"chip": "m4"}}
  }
}
```

The reservation alone does not register a runner. The Mac also needs a locally approved profile and the [GitHub scale set pilot](../Testing/ServerTesting.md#plan-a-live-pilot). Include `pool: tools` in a [launch request](LaunchTemplates.md) for the second Mac. An unpooled request cannot use it.

## Start the container

Run from the working directory as the same non-root user on a Linux host with a standard Docker Engine. Replace `10.0.0.5` with the private address on that host. Omit the second port mapping if you left Desktop disabled. The container listens on its internal interfaces. Restrict access from other containers and enforce network policy on both published ports.

```sh
docker run -d --name spooktacular-server \
  --user "$(id -u):$(id -g)" --read-only --cap-drop=ALL \
  --security-opt=no-new-privileges \
  --tmpfs "/run/spook:rw,nosuid,nodev,noexec,uid=$(id -u),gid=$(id -g),mode=0700" \
  --mount "type=bind,src=$PWD/config,dst=/config,readonly" \
  -p 10.0.0.5:7443:7443 -p 10.0.0.5:9443:9443 \
  ghcr.io/spooky-labs/spooktacular-server:v0.3.0
docker logs spooktacular-server
```

The image runs as UID 65532 by default. The example overrides that UID so the process can read the server account’s files. Keep the administrative Unix socket inside the container. Check `docker ps` and resolve any startup errors before enrolling hosts.

## Keep reservations across restarts

The minimal setup keeps reservations in memory. Restarting loses them while VMs can keep running. Reconcile the Macs before scheduling more work. For persistent operation, configure PostgreSQL before assigning work. Add one of these settings at the top level of `config/server.json`.

- **PostgreSQL**. Set `"DatabaseFile": "/config/postgres.dsn"`. Give the service its own login and database. Keep the pgx connection string in a mode 0600 file. For a remote database, use `sslmode=verify-full`, the provider hostname and a trusted CA file mounted under `/config`.
- **RDS or Aurora**. Use `Database.Auth` set to `aws-iam` with the AWS role of the server and the actual instance or writer endpoint.
- **Cloud SQL**. Use `Database.Auth` set to `cloud-sql-proxy` with the Cloud SQL Auth Proxy and a private connection to the proxy.

Keep database credentials on Server. Check the startup log for `postgres=true`. Only run one active Server per database.

Server v0.3.0 keeps settled reservations in PostgreSQL and looks them up when needed. If you read the private `GET /v1/inventory` endpoint, follow the response’s `next` cursor with `?after=<next>` until empty. The default page contains up to 256 reservations. The host list repeats on each page.

Saved job output has no expiry by default. Set `JobOutputRetentionDays` to a positive number of days only if you want Server to permanently remove eligible output from settled jobs. It keeps the reservation IDs for retries.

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
