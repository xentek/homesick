+++
title = "Castle layout"
linkTitle = "Castles"
description = "See how files under home/ map to your own home directory."
+++

A castle is a Git repository. Run `homezick new work` to start one
in `~/.homezick/repos/work`. Replace the example file with your own
dotfiles. A castle might look like this.

```text
work/
├── .homezick_subdir
└── home/
    ├── .vimrc
    └── .config/
        └── nvim/
            └── init.lua
```

## Share a directory

Put `.config` on its own line in the root `.homezick_subdir` file.
Homezick will link `~/.vimrc` and `~/.config/nvim`, leaving other
applications in `~/.config` alone. Without that line, the whole
`.config` directory would be a link candidate.

Preview the links with `homezick link work --dry-run`. Back up conflicting
files before replacing them. See the [link guide](../commands/link/) for details.

Existing castles in `~/.homesick/repos` work without migration. Use
`homezick list` to locate them.
