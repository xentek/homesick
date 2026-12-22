---
title: homezick commit (unsupported)
linkTitle: commit
description: Commit is intentionally unsupported. Manage Git history directly.
usage: homezick commit
---

Commit is intentionally unsupported.

This command does not exist in Homezick. Review staged changes and commit directly with `git`.

```sh
homezick open <castle>                         # enter the castle
git diff --cached                              # review what will be committed
git add -- home/.vimrc                         # stage specific files
git commit -m "update vim config"              # commit
exit                                           # return to your shell
```

**Why not through Homezick?** A commit command would need to handle staging, message editing, amending, squashing, and more — each with different user expectations. You already have `git commit` with all the flexibility you need.

Homezick intentionally leaves repository work to you.

**See also:** [Unsupported commands](./unsupported/) — full list and rationale.
