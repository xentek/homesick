---
title: Unsupported commands
linkTitle: unsupported
description: Commands intentionally left out of Homezick — and why.
usage:
---

Homezick has two categories of unsupported commands: those we **intentionally leave to Git**, and those we **disabled for security**.

## Left to Git

Homezick does not implement:

| Command | Why | Git alternative |
| --- | --- | --- |
| `push` | Too narrow — Git has many more operations | `git push` |
| `commit` | Would need staging, messages, amending, squashing | `git commit` |
| `track` | Ruby-specific pattern that doesn't fit Homezick's `home/` structure | `mv` + `git add` + `git commit` |
| `diff` | No value over `git diff` | `git diff` |
| `status` | No Homezick-specific state to report | `git status` |

**The philosophy:** You already have `git` on your PATH. Managing a castle's Git history through Homezick would open the door to supporting the entire Git surface area — rebase, merge, cherry-pick, reset, reflog, bisect — each with their own edge cases and user expectations. That's a lot of tool to build and maintain for operations you can do in two keystrokes with `git`.

The recommended workflow is simple:

```sh
homezick open <castle>   # enter the castle
# ... do Git work ...    # git status, git add, git commit, git push
exit                     # return to your shell
```

## Disabled for security

Homezick also refuses to implement:

| Command | Why |
| --- | --- |
| `exec` | Running caller-supplied commands can execute code outside your control |
| `exec_all` | One mistake could affect every checkout |
| `rc` | Ruby Homesick's `rc` evaluated Ruby from `.homesickrc` — Homezick never evaluates repository hooks |

Move reviewed setup steps to a wrapper script you control that calls Homezick explicitly.

## Flags

Homezick also removed or deprecated several flags:

| Flag | Status | Notes |
| --- | --- | --- |
| `--pretend` | Removed | Use `-d` or `--dry-run` instead |
| `--no-pretend` | Removed | Deprecated and removed |
| `--skip-pretend` | Removed | Deprecated and removed |
| `--skip-skip` | Removed | Deprecated and removed |
| `--skip-quiet` | Removed | Deprecated and removed |
| `-v`, `--version` | Deprecated | Use `homezick version` instead |

These flags were removed because their functionality is either covered by better alternatives (`--dry-run` replacing `--pretend`) or is a separate concern (`version` has its own command).

## Contributing

Issues and pull requests to implement any of the unsupported commands listed above will be closed as wontfix. This is intentional.

If you have feedback on the philosophy or want to discuss a specific use case, open an issue with the discussion label rather than a feature request.
