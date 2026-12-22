---
title: homezick update
linkTitle: update
description: Fast-forward a castle from its remote repository.
usage: homezick update <castle>
---

Fast-forward a castle from its remote repository.

```sh
homezick update work
```

Searches `~/.homezick/repos` then `~/.homesick/repos`. Fetches from `origin` and only fast-forwards if the castle is clean and strictly behind. Equal tips need no changes (no error, no action).

**Homezick will not update if there are:**

- Local commits
- Uncommitted changes
- Untracked files
- Interrupted operations
- Unsafe overwrites

Inspect problems with `git status` inside the castle.

This is the equivalent of `homesick update`. The key difference: Homezick only fast-forwards. It does not merge. This avoids merge conflicts and keeps the history linear — because dotfiles rarely need merge commits.

Homezick does not add or remove links — it only updates the Git checkout. Run `homezick link` after updating to pick up new files.

**Homesick comparison:** This is the equivalent of `homesick update <castle>`. The `pull` alias matches Ruby homesick's naming but uses these same fast-forward checks.

**Flags:** `-d` (dry-run). `-q` (quiet).
