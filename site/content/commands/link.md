+++
title = "homezick link"
linkTitle = "link"
description = "Preview and create links from a castle into your home directory."
usage = "homezick link <castle> [--dry-run] [--skip | --force]"
+++

Homezick links entries under the castle’s `home/` into your home directory.
For a shared folder named in the manifest, it links the folder’s children.
Check the [castle layout](../../castles/) before your first run.

## Preview and apply

```sh
homezick link work --dry-run
homezick link work
```

Review each conflict before confirming. Use `--skip` to keep existing files.
**Replacing a real directory deletes its contents.** The `--force` flag
approves replacements without prompting.

Run `homezick unlink work` to remove the matching links. Unlinking keeps
the castle and cannot restore files you replaced.
