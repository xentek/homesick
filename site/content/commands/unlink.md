---
title: homezick unlink
linkTitle: unlink
description: Remove links to a castle's files without removing the castle.
usage: homezick unlink <castle>
---

Remove links to a castle's files without removing the castle itself.

```sh
homezick unlink work
```

Removes only links matching the castle's current `home/` entries. Uses the same `.homezick_subdir` rules as `link`. Missing destinations are safe to skip.

Stale links outside the current layout are not discovered. If a castle's manifest changed, old links may remain — remove them manually.

**Homesick comparison:** This is the equivalent of `homesick unsymlink <castle>`.

**When to use this:**

- Before editing a castle's files and re-linking with new paths
- After moving files out of the castle to a new one
- To temporarily stop using a castle without deleting it

**Flags:** `-d` (dry-run) previews which links would be removed. `-q` (quiet).
