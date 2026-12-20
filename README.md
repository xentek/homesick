# Homesick

Homesick is a small Zig CLI for managing dotfiles. Each dotfiles repository is
called a *castle* and lives under `~/.homesick/repos`.

**Homesick is in development.** Add a castle, link its dotfiles into your
home directory and update it from Git. You can unlink it later without
removing the repository.

If you use Ruby Homesick, keep it installed and run this build by its full
path to avoid shadowing your existing command.

## Install or upgrade

Choose the [latest stable release](https://github.com/xentek/homesick/releases/latest).
You can also [build from source](#build-and-try-it).
The [full releases page](https://github.com/xentek/homesick/releases) includes
release candidates and builds with metadata.

Download `SHA256SUMS` and the matching archive into an empty directory.
Replace `v0.0.0` with the release tag when installing a newer version.

| System | `uname -m` | Archive |
| --- | --- | --- |
| Linux | `x86_64` | `homesick-v0.0.0-linux-x86_64.tar.gz` |
| Linux | `aarch64` | `homesick-v0.0.0-linux-arm64.tar.gz` |
| macOS Intel | `x86_64` | `homesick-v0.0.0-macos-x86_64.tar.gz` |
| macOS Apple silicon | `arm64` | `homesick-v0.0.0-macos-arm64.tar.gz` |

Set `archive` to your filename. Verify the checksum before extracting.
The following example uses Linux x86_64. On macOS, use `shasum -a 256 -c`
in place of `sha256sum -c`.

```sh
archive=homesick-v0.0.0-linux-x86_64.tar.gz
awk -v name="$archive" '$2 == name' SHA256SUMS | sha256sum -c - &&
  tar -xzf "$archive" homesick &&
  ./homesick version
```

Check that the version matches the tag. To install or upgrade, copy the
verified executable into a directory on your PATH. Confirm replacement
only if the existing file is the Homesick binary you intend to upgrade.

```sh
mkdir -p "$HOME/.local/bin"
cp -i homesick "$HOME/.local/bin/homesick"
export PATH="$HOME/.local/bin:$PATH"
homesick version
```

Add the export to your shell profile to keep it across sessions.

## Check the installed version

```console
$ homesick version
homesick v0.0.0
```

The command prints the full tag embedded at build time, including any
prerelease or build suffix such as `v1.2.3-rc.1+build.2`. It works offline
without Git, a checkout or `HOME`. It takes no arguments or flags.

## Build and try it

Use Zig 0.17.1 on Linux or macOS. From the repository root, run

```sh
zig build -Doptimize=ReleaseFast
./zig-out/bin/homesick version
# homesick v0.0.0
./zig-out/bin/homesick help
```

To install the binary for your user, first check that the destination is
free. The following commands prompt before replacing an existing file.

```sh
mkdir -p "$HOME/.local/bin"
cp -i zig-out/bin/homesick "$HOME/.local/bin/homesick"
```

Include `$HOME/.local/bin` in your `PATH` to run `homesick` from any directory.

## Get help

Run `homesick help` to see the command list. Give a command
name to see its usage, examples, flags and common errors.

```sh
homesick help
homesick help add
homesick help update
```

Homesick accepts `clone` as an alias for `add` and `pull` as an
alias for `update`. Both spellings use the same arguments and help page.
For example, `homesick help clone` shows the `add` page. The v0.1.0 release
and earlier support only the help overview.

## Add a castle

Use `homesick add <git-repo> [castle]` starting with v0.3.0. Install Git
on your PATH and set `HOME` to an absolute directory. Homesick uses your existing Git
authentication and transport settings.

```sh
homesick add https://github.com/example/dotfiles.git
homesick add ../dotfiles.git work
```

The first example uses Git's default name and creates
`~/.homesick/repos/dotfiles`. The second resolves the local path from
the directory where you ran Homesick and stores the checkout in
`~/.homesick/repos/work`. The alias `homesick clone` takes the same arguments.

Choose a single directory name without a leading dash. The names `.`, `..`
and `.git` are reserved. Homesick refuses existing destinations, even empty
directories and symlinks. It also refuses symlinks at `~/.homesick` or
`~/.homesick/repos`.

Adding a castle leaves its `.homesickrc` untouched and creates no links.
Use `homesick link` as a separate step.

## Link a castle

Use `homesick link <castle>` starting with v0.4.0. If you use Ruby Homesick,
you can reuse your castles in `~/.homesick/repos`. Review the castle's
`home/` and `.homesick_subdir` before linking. Homesick ignores
`.homesickrc` and leaves existing links to the same entries in place.

```sh
homesick link work
```

Homesick links each file or directory directly under the castle's `home/`
into your home directory, including hidden entries. For example, `~/.vimrc`
points to `~/.homesick/repos/work/home/.vimrc`. Editing it edits the castle.

To share a directory, put its path relative to `home/` on a line in
`~/.homesick/repos/work/.homesick_subdir`. For example, listing `.config`
keeps `~/.config` a real directory and links each child such as
`~/.config/nvim`. Other files in `~/.config` stay in place. Listing only
`.config/app` links its children and skips its siblings. List both levels
to include those siblings too. Missing shared directories in the castle
and symlinked parent directories stop linking.

**Replacing a real directory deletes its entire contents.** At a conflict,
check the displayed destination and source before answering.

- Type `y` or `yes` to replace the entry. Replacing a symlink leaves its
  target intact.
- Press Enter or type `n` to keep the entry and continue.
- Type `q` to stop. Closed input also stops the command at a conflict.

Earlier changes remain if linking stops. Run the command again to resume.

## Unlink a castle

Use `homesick unlink <castle>` starting with v0.5.0.

```sh
homesick unlink work
```

Homesick uses the same `home/` and `.homesick_subdir` layout as `link`.
It removes a symlink only when its absolute or relative target matches
the corresponding entry in this castle. For example, it removes a link
from `~/.vimrc` to `~/.homesick/repos/work/home/.vimrc` and leaves the
castle file intact.

Real files, directories, shared parents and links to other castles stay
in place. Homesick reports skipped paths, including missing destinations
and links it cannot verify. You can run `unlink` again safely. It stops
if a shared parent is a symlink or a removal fails.

Unlink before moving or deleting entries in the castle or changing
`.homesick_subdir`. Homesick checks only the current layout. It leaves
stale links outside that layout for you to review.

## Update a castle

The development build supports `homesick update <castle>`. In v0.5.0 and
earlier this command is unavailable. Use Git with support for
`git fetch --porcelain`. The castle must be a Git working tree with a
checked-out branch tracking exactly one branch on `origin`.

```sh
homesick update work
```

Homesick checks for local changes, fetches the tracked branch and
compares the exact fetched commit with the local branch. Fetching may
refresh remote-tracking metadata even when the update stops.

- **Already current** — the command succeeds without changing the checkout.
- **Behind** — Homesick rechecks the branch, tracking configuration and
  working files, then fast-forwards to the fetched commit.
- **Ahead or diverged** — Homesick refuses the update, even if Git could
  merge the changes automatically.

Staged, unstaged, untracked or conflicted files, dirty submodules and
unfinished Git operations block the update. Homesick also refuses hidden
index changes such as `skip-worktree` or `assume-unchanged` entries and
checks for ignored files an update could overwrite.

`homesick pull` is an alias for `homesick update`. Neither command creates a
merge commit, rebases, stashes, pushes or changes your links. Existing
symlinks reflect changes to their targets. Run `homesick link work` to
link new entries and review stale links if the castle layout changed.

If an update stops, inspect the castle directly before retrying.

```sh
cd ~/.homesick/repos/work
git status
git branch -vv
```

Use Git directly inside the castle for commits, pushes and conflict resolution.

## Development

```sh
zig fmt --check build.zig src
zig build test
```

The test step requires Git and Python 3. It runs Zig unit tests and CLI
tests using disposable homes and local repositories. Release builds
take the annotated tag as a build option, for example `zig build -Doptimize=ReleaseFast -Dtag=v0.0.0`.

See [Contributing](CONTRIBUTING.md) for the PR workflow, local CI checks
and Linux line coverage instructions. The coverage target is at least 70%.

## Maintainer releases

Squash merge via a PR, wait for CI on `main`, then push one annotated
`vX.Y.Z` tag per commit. GitHub Actions repeats the checks, tests all four
archives on native runners and publishes them with SHA-256 checksums.
Only plain versions become Latest. See the [tagging and retry instructions](CONTRIBUTING.md#publish-a-release).

## License

[MIT](LICENSE)
