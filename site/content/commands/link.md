---
title: homezick link
linkTitle: link
description: Link a castle's files into your home directory.
usage: homezick link <castle> [--dry-run] [--skip | --force]
---

Link a castle's files into your home directory.

## Quick start

```sh
homezick link work --dry-run   # preview what will change
homezick link work             # apply
```

## How it works

Each castle lives in `~/.homezick/repos/<name>/home/`. Homezick links those
files into your home directory:

```
work/home/.vimrc              →  ~/.vimrc
work/home/.config/nvim/init.lua →  ~/.config/nvim/init.lua
```

Directories are linked as whole units. If `home/.config` is a link candidate,
the entire `.config` directory becomes a symlink — which means all its
applications are linked together, not individually.

To link only specific subdirectories, list them in `.homezick_subdir`:

```text
.config
.local
```

This links only the children of `.config` and `.local` — leaving other
applications in `~/.config` untouched. See [Castle layout](../castles/) for
the full format.

## Conflicts

If a file already exists, Homezick asks before replacing it:

- **y** — replace it (deletes directory contents)
- **s** — skip it, leave existing file
- **q** — stop linking

For automation, use `--skip` or `--force`:

```sh
homezick link work --skip     # keep existing files
homezick link work --force    # replace without prompting
```

## Undo

```sh
homezick unlink work           # remove links, keep the castle
```

Unlinking doesn't restore files you replaced. If you want to go back,
restore from your dotfiles repo or a backup.

## Flags

- `-d`, `--dry-run` — preview changes without linking anything
- `-q`, `--quiet` — suppress routine messages
- `-f`, `--force` — replace conflicts without prompting
- `-s`, `--skip` — keep conflicts without prompting
