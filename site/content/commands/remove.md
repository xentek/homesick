---
title: homezick remove
linkTitle: remove
description: Remove a castle and all its links.
usage: homezick remove <castle>
---

Remove a castle's local checkout and all its links.

```sh
homezick remove work --dry-run   # preview
homezick remove work              # confirm and remove
```

Shows the checkout path and matching links before asking for confirmation. Only removes a clean standalone clone with verified origin refs.

**Homezick is conservative about removal.** It checks for:

- Local (uncommitted) changes
- Ignored files
- Stashes
- Uncertain backups
- Duplicate names in both stores

If any of these are present, removal is blocked. Homezick would rather refuse a valid removal than accidentally delete your dotfiles. Press `y` or `yes` to confirm. `EOF` (Ctrl-D) cancels. Inspect the castle with `homezick list <castle>` and `git status` inside it if removal is blocked.

The remote is never deleted — only the local checkout. This is the only way to fully delete a castle managed by Homezick.

This is the equivalent of `homesick destroy`. The safety checks are stricter — where homesick asks yes/no, Homezick inspects first.

**Aliases:** `destroy` (Ruby homesick compat), `rm` (convenience).

**Flags:** `-d` (dry-run) previews without checking remote refs. `-q` (quiet).
