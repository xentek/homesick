---
title: homezick status (unsupported)
linkTitle: status
description: Status is intentionally unsupported. Use Git directly.
usage: homezick status
---

Status is intentionally unsupported.

This command does not exist in Homezick. Inspect the working tree with `git status`.

```sh
homezick open <castle>       # enter the castle
git status                   # inspect the working tree
exit                         # return to your shell
```

**Why not through Homezick?** `git status` is fast, familiar, and shows exactly what you need. There's no Homezick-specific state that requires a custom status command.

Homezick intentionally leaves repository work to you.

**See also:** [Unsupported commands](./unsupported/) — full list and rationale.
