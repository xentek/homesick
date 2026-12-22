---
title: homezick list
linkTitle: list
description: List all castles or show the path to a specific one.
usage: homezick list [castle]
---

List all castles or show the path to a specific one.

```sh
homezick list                          # list all castles
homezick list work                     # print work's path
cd "$(homezick list work)"             # jump to a castle
```

This is the equivalent of `homesick list` (no arguments) and `homesick show_path <castle>`.

Without arguments, lists castles from both stores (`~/.homezick/repos` and `~/.homesick/repos`). Shows name, remote URL, absolute path, and migration status. Remote credentials are hidden.

With a name, prints just the absolute path — useful for `cd` or scripts.

If a name exists in both stores, Homezick resolves it to `~/.homezick/repos` and warns. A missing name returns an error.

**Flags:** `-q` (quiet).
