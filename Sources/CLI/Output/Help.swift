let help = """
spook \(spookVersion) · Spooky Labs

Usage
  spook [--color auto|always|never] COMMAND [OPTIONS]
  spook --help | --version

Commands
  spook info                          Host and service capabilities
  spook service status                Check the local daemon
  spook image pull                    Cache Apple's latest compatible IPSW
  spook create NAME [--ipsw FILE]     Install macOS 27+ (latest by default)
  spook create NAME --os linux --image FILE
                                      Import an SSH-ready ARM64 EFI raw disk
  spook template create TEMPLATE --from NAME
  spook template list | template rm TEMPLATE --yes
  spook create NAME --from TEMPLATE [--ephemeral]
  spook snapshot create NAME LABEL | snapshot list NAME
  spook snapshot restore NAME LABEL --yes | snapshot rm NAME LABEL --yes
  spook run NAME [--wait] [--timeout SECONDS] [--password-stdin] [--setup FILE]
  spook wait NAME [--timeout SECONDS]
  spook account add NAME --user USER --password-stdin
                                      Read guest admin password then new password
  spook provision NAME [--password-stdin] [--timeout SECONDS]
                                      Retry SSH public-key setup
  spook ps [-a | --all] [--json]      Active machines, or all with -a
  spook inspect NAME                  Configuration and runtime state as JSON
  spook network list [--json]         Reserved private networks
  spook ip NAME                       Reserved address
  spook ssh NAME                      Connect with OpenSSH
  spook exec NAME -- COMMAND          Run a remote shell command over SSH
  spook pause NAME | resume NAME      Pause or resume execution
  spook stop NAME [--ssh | --force]   Request shutdown, use guest sudo, or cut power
  spook restart NAME [--ssh | --force] [--wait] [--timeout SECONDS] [--setup FILE]
                                      Stop and boot again
  spook rm NAME [--yes]               Permanently delete a stopped machine

Create options
  --cpus N    --memory 8G    --disk 64G (macOS)    --user developer

  --full-name NAME    --auto-login    --no-remote-login    --ssh-key PUBLIC_KEY_FILE
  --ephemeral removes the VM and its snapshots on clean shutdown or explicit power-off.
  --ssh-key waits for SSH on first boot and accepts the first host key for this VM.

macOS first boot prompts for a guest password. For unattended startup, pipe
one line from a secret store to spook run NAME --password-stdin.
Linux imports keep their existing users and disk size. Use --user to select the Linux SSH account.

Output
  --color auto (default) uses terminal colors unless NO_COLOR is set or TERM=dumb.
  --color always forces color. --color never disables it. JSON and IPs stay plain.
  See man spook for examples, first boot, networking and troubleshooting.
"""
