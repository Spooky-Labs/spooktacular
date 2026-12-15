Spooktacular is a command-line VM manager for Apple silicon Macs running macOS 27 or later.

Download the ZIP and checksum, verify them with `shasum -a 256 -c *.zip.sha256`, and extract the ZIP. From the extracted Spooktacular directory, run:

```sh
sudo ./install.sh "$PWD" "$USER"
spook info
spook create dev
spook run dev --wait
spook ssh dev
```

This installer is for a new installation. For headless guests that ignore power requests, use `spook stop dev --ssh`. Separate NAT subnets do not guarantee traffic isolation. Check your host and VPN routes before using untrusted guests.
