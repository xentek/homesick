+++
title = "Install Homezick"
linkTitle = "Install"
description = "Install or upgrade Homezick on Linux and macOS."
+++

The installer supports Linux and macOS on x86_64 and ARM64. You need
`curl`, `jq`, `tar`, `gzip`, Cosign 3.x and either `sha256sum` or `shasum`. Install Git
to clone and update castles.

## Review and install

Use the [installer from the repository](https://github.com/xentek/homezick/blob/main/installer.sh).
Download it, review it, then run it as your own user.

```sh
curl -qfsSL https://raw.githubusercontent.com/xentek/homezick/main/installer.sh -o installer.sh
less installer.sh
sh installer.sh
```

Install Cosign from a trusted package manager (for example,
`brew install cosign`) or follow the [Cosign installation guide](https://docs.sigstore.dev/cosign/system_config/installation/).
The installer verifies the signed checksum manifest against the Homezick
release workflow and exact tag before checking the archive. Starting with
v0.17.0, releases include a Sigstore bundle. Older releases require manual
checksum verification. Review the installer script itself before running it.

By default the executable goes in `~/.local/bin`. Follow the PATH advice
printed by the installer, start a new shell and run `homezick version`.
The optional `homesick` shortcut supports only part of the Ruby CLI.
You can keep the gem and existing castles.

Prefer to install manually? Follow the [archive instructions](https://github.com/xentek/homezick#install-manually).
