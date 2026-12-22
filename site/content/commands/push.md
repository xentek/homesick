---
title: homezick push (unsupported)
linkTitle: push
description: Push is intentionally unsupported. Manage Git history directly.
usage: homezick push
---

Push is intentionally unsupported.

This command does not exist in Homezick. If an upstream is configured, run `git push` directly.

```sh
homezick open <castle>       # enter the castle
git push                     # push your changes
exit                         # return to your shell
```

**Why not through Homezick?** Git has many more operations than `push`. Managing `push` in Homezick would open the door to supporting the entire Git surface area — rebase, merge, cherry-pick, reset, reflog — each with their own edge cases. You already have `git` on your PATH. Use it.

Homezick intentionally leaves repository work to you.

**See also:** [Unsupported commands](./unsupported/) — full list and rationale.
