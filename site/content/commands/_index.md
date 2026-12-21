+++
title = "Command reference"
linkTitle = "Commands"
description = "Find the command to create, link, update or remove a castle."
+++

Use `homezick help <command>` for syntax, flags and examples.

| Command | Purpose |
| --- | --- |
| `add` | Clone a Git repository as a castle. |
| `new` | Initialize a local castle. |
| `list` | List castles or print one castle’s path. |
| `open` | Open a shell in a castle. |
| [`link`](link/) | Link castle entries into your home directory. |
| `unlink` | Remove matching links and keep the castle. |
| `update` | Fast-forward a clean castle from its remote. |
| `remove` | Remove a verified local checkout and its links after confirmation. |
| `migrate` | Move legacy castles and rename their manifests. |
| `doctor` | Diagnose installation, prerequisites and castle layout. |
| `version` | Print the installed version. |
| `help` | List commands or explain one. |

Preview filesystem changes with `--dry-run` on commands that support it.
