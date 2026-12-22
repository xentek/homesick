---
title: homezick add
linkTitle: add
description: Clone a Git repository as a castle.
usage: homezick add <git-repo> [castle]
---

Clone a Git repository as a castle.

```sh
homezick add https://github.com/example/dotfiles.git work
```

Accepts a Git URL or local filesystem path. Clones into `~/.homezick/repos/<castle>/`. Omit the castle name to let Git choose it (uses the repo name), or provide one.

Names must be free in both `~/.homezick/repos` and `~/.homesick/repos` — Homezick reads from both stores, so a name collision anywhere stops the clone.

Adding a castle does **not** link files. Run `homezick link work` separately after adding.

This is the equivalent of `homesick clone` — same idea, same workflow. Homezick adds one improvement: local paths are accepted, so you can develop a castle in place before pushing it upstream.

**Flags:** `-q` (quiet). `-d` (dry-run) previews without remote access.
