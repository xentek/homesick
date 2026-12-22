---
title: homezick doctor
linkTitle: doctor
description: Diagnose Homezick installation and castle layout.
usage: homezick doctor
---

Check that Homezick and your dotfile setup are in good shape.

```sh
homezick doctor                # run diagnostics
echo $?                        # 0 = good, non-zero = problems found
```

Verifies that required tools are available (Git, `sha256sum`/`shasum`, `tar`, `gzip`), validates the castle store, and scans for common issues:

- Missing or broken remotes
- Local changes that might cause problems
- Duplicate names in both stores
- Unsafe paths or permissions
- Migration status — are castles in the old or new location?

This is read-only. Nothing is modified. Returns a non-zero exit code if problems were found — useful for scripts or CI.

Run this after installing Homezick for the first time, or if something feels wrong.

**Flags:** `-q` (quiet). Diagnostic output remains visible even with `--quiet`.
