---
title: homezick diff (unsupported)
linkTitle: diff
description: Diff is intentionally unsupported. Use Git directly.
usage: homezick diff
---

Diff is intentionally unsupported.

This command does not exist in Homezick. Review unstaged changes with `git diff`.

```sh
homezick open <castle>       # enter the castle
git diff                     # review unstaged changes
exit                         # return to your shell
```

**Why not through Homezick?** `git diff` already does exactly what you need. Adding a wrapper would add no value.

Homezick intentionally leaves repository work to you.

**See also:** [Unsupported commands](./unsupported/) — full list and rationale.
