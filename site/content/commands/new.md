---
title: homezick new
linkTitle: new
description: Create a new local castle from scratch.
usage: homezick new <castle> [path] [--subdir]
---

Create a new local castle from scratch with a starter layout and Git initialized.

```sh
homezick new work --subdir
```

Creates a castle at `~/.homezick/repos/<castle>/`, initializes Git, and writes a sample `home/.homezick-example` file. Try it with `homezick link` to see how files map into your home directory.

The second argument (optional) sets the parent directory. Unlike Ruby homesick, the castle name is *always* the final component — so the path is always predictable.

Use `--subdir` to create a shared `.config` directory placeholder inside `home/`. See [Castle layout](../castles/) for how shared subdirectories work.

Run `homezick unlink` before replacing the example with your own dotfiles.

Use `add` for external repos. Use `new` for your own.

This is the equivalent of `homesick generate`. Same idea, but the castle name is always the last path component.

**Flags:** `-q` (quiet). `-d` (dry-run). `--subdir` creates a shared directory placeholder.
