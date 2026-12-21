+++
title = "Install Homezick"
linkTitle = "Install"
description = "Install or upgrade Homezick on Linux and macOS."
+++

The installer supports Linux and macOS on x86_64 and ARM64. You need
`curl`, `jq`, `tar`, `gzip` and either `sha256sum` or `shasum`. Install Git
to clone and update castles.

## Review and install

Use the [installer from the repository](https://github.com/xentek/homezick/blob/main/installer.sh).
Download it, review it, then run it as your own user.

```sh
curl -qfsSL https://raw.githubusercontent.com/xentek/homezick/main/installer.sh -o installer.sh
less installer.sh
sh installer.sh
```

The installer checks the archive against the latest stable release’s
checksums. This detects damaged downloads. The checksums are published
alongside the archive and do not authenticate the publisher independently.

By default the executable goes in `~/.local/bin`. Follow the PATH advice
printed by the installer, start a new shell and run `homezick version`.
The optional `homesick` shortcut supports only part of the Ruby CLI.
You can keep the gem and existing castles.

Prefer to install manually? Follow the [archive instructions](https://github.com/xentek/homezick#install-manually).
