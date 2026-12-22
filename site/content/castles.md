+++
title = "Castle layout"
linkTitle = "Castles"
description = "See how files under home/ map to your own home directory."
+++

A castle is a Git repository. Run `homezick new work` to start one in `~/.homezick/repos/work`. Replace the example file with your own dotfiles. A castle might look like this:

```text
work/
├── .homezick_subdir
└── home/
    ├── .vimrc
    └── .config/
        └── nvim/
            └── init.lua
```

## Shared directories

Put `.config` on its own line in `.homezick_subdir`. Homezick links the children of `.config` — so `~/.config/nvim` gets linked while other apps in `~/.config` stay untouched. Without that line, the whole `.config` directory would be a single link candidate.

Preview the links with `homezick link work --dry-run`. Back up conflicting files before replacing them. See [link](../commands/link/) for details.

## Existing castles

Castles from Ruby homesick in `~/.homesick/repos` work without migration. Homezick searches both stores and warns on duplicate names. Use `homezick list` to locate them, or run `homezick migrate` to move them to the new store.
