---
title: homezick track (unsupported)
linkTitle: track
description: Track is intentionally unsupported. Move files directly with Git.
usage: homezick track
---

Track is intentionally unsupported.

This command does not exist in Homezick. Track was a Ruby Homesick command that moved a file and linked it back — a pattern that doesn't translate well to Homezick's design.

```sh
homezick open <castle>                         # enter the castle
mv ~/.vimrc home/.vimrc                        # move the file under home/
git status                                     # review what changed
git add -- home/.vimrc                         # stage the move
git commit -m "move .vimrc into castle"        # commit
homezick link <castle>                         # re-link with updated paths
exit                                           # return to your shell
```

**Why not through Homezick?** Ruby Homesick's `track` moved a file and linked it back — a workaround for a different castle structure. Homezick uses `home/` directories where files are placed directly, making the move-staging-commit-link workflow straightforward without a special command.

Homezick intentionally leaves repository work to you.

**See also:** [Unsupported commands](./unsupported/) — full list and rationale.
