---
title: homezick help
linkTitle: help
description: List commands or explain a specific one.
usage: homezick help [command]
---

List all available commands or explain a specific one.

```sh
homezick help          # list all commands
homezick help link     # details for the link command
```

With no arguments: lists all commands with a one-line description.
With a command name: prints full usage, flags, and description for that command.

Recognizes aliases — `homezick help clone` shows the same output as `homezick help add`.

This is the primary way to learn about a command. There is no man page.
