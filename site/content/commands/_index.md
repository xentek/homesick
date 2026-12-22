+++
title = "Command reference"
linkTitle = "Commands"
description = "Find the command to create, link, update or remove a castle."
+++

Use `homezick help <command>` for syntax, flags and examples.

| Command | Purpose |
| --- | --- |
| [`add`](add/) | Clone a Git repository as a castle. |
| [`doctor`](doctor/) | Diagnose installation, dependencies and castle layout. |
| [`help`](help/) | List commands or explain one. |
| [`link`](link/) | Link a castle's files into your home directory. |
| [`list`](list/) | List castles or print one castle's path. |
| [`migrate`](migrate/) | Move legacy homesick castles to the new store. |
| [`new`](new/) | Create a new local castle from scratch. |
| [`open`](open/) | Start a shell inside a castle directory. |
| [`remove`](remove/) | Remove a castle and all its links. |
| [`unlink`](unlink/) | Remove a castle's links, keep the checkout. |
| [`update`](update/) | Fast-forward a castle from its remote. |
| [`version`](version/) | Print the installed version. |

Preview changes with `--dry-run` on commands that support it.

## Unsupported commands

`push`, `commit`, `track`, `diff`, `status`, `exec`, `exec_all` and `rc` are intentionally unsupported. See [Unsupported commands](unsupported/) for the rationale and alternatives.
