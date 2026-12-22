+++
title = "Homezick"
description = "Manage your dotfiles with Git and symbolic links on Linux and macOS."
+++

Homezick links files from a Git repository into your home directory. Keep each configuration in its own repository, called a *castle*.

You probably already use dotfiles. Maybe you've copied `.vimrc` between machines, or kept a Google Doc of config snippets. Homezick makes that repeatable: your dotfiles live in Git repos, and Homezick links them in. That's it.

No Ruby dependency. No hidden state. Just `homezick link work` and your nvim config appears where it belongs.

### Why Homezick?

- **Zero dependencies.** Homezick is a compiled binary. No Ruby, Python, or Node — install it on a bare system and use it immediately.
- **Built for homesick users.** If you've used Ruby homesick, Homezick feels familiar. Castles, linking, `--dry-run` — same concepts. The `migrate` command moves your existing castles over.
- **Safe by default.** Removing a castle checks for local changes before deleting. Updating a castle fast-forwards instead of merging — no unexpected conflicts.
- **You manage Git.** Homezick doesn't wrap `git push` or `git commit`. Run `homezick open <castle>` and use `git` directly.

### Quick start

```sh
sh <(curl -qfsSL https://raw.githubusercontent.com/xentek/homezick/main/installer.sh)
homezick add https://github.com/example/dotfiles.git work
homezick link work --dry-run
homezick link work
```
