---
title: homezick open
linkTitle: open
description: Start an interactive shell inside a castle directory.
usage: homezick open <castle>
---

Start an interactive shell inside a castle directory.

```sh
homezick open work           # start a child shell in the castle
cd "$(homezick list work)"   # change your current directory instead
```

Homezick searches `~/.homezick/repos` then `~/.homesick/repos` for the castle and launches your default shell at its root. Type `exit` to return to your original directory.

**Why not `cd`?** Homezick's `open` (aliased as `cd`) opens a *child* shell. A child shell cannot change the parent shell's directory — that's by design. If you want to change your current directory, use the `cd "$(homezick list work)"` pattern above.

**Flags:** `--dry-run` prints the shell and path without launching. `--quiet` suppresses the "starting shell" message.
