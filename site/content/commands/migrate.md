---
title: homezick migrate
linkTitle: migrate
description: Move legacy castles from Ruby homesick to Homezick.
usage: homezick migrate
---

Move legacy castles from Ruby homesick into Homezick's store and update their manifest paths.

```sh
homezick migrate --dry-run   # preview what would move
homezick migrate              # move castles to the new store
```

Searches `~/.homesick/repos` for castles that haven't been moved yet. Moves each castle to `~/.homezick/repos/<castle>/`, renames `.homesick_subdir` files to `.homezick_subdir`, and retargets owned links.

Castles already in the new store are skipped — this is a no-op for them.

**This only needs to be run once.** After migration, all castles live in the new store and Homezick reads from there.

**Note for Ruby Homesick users:** tracked renames will change `git status` inside each castle and may temporarily affect Ruby Homesick. Review with `git status` in each castle after migration. Ruby Homesick can still read the castles — it just won't find the `.homesickrc` files until you migrate.

This command is unique to Homezick. Ruby homesick has no equivalent — its castles always lived in `~/.homesick/repos`. Homezick uses a separate store to avoid namespace collisions and to make it clear which tool manages each castle.

**Flags:** `-d` (dry-run). `-q` (quiet).
