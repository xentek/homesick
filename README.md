![Homezick](site/static/images/homezick.svg)

# Homezick

**Every $HOME is a $CASTLE**

Homezick (pronounced “homesick”) is a small dotfile manager inspired by
[Ruby Homesick](https://github.com/technicalpickles/homesick). Written in Zig,
it ships as a standalone executable for Linux and macOS on x86_64 and ARM64.
Install system Git for cloning, creating, listing repository remotes, updating
and safely removing castles. Linking and unlinking work without Git.

## Install or upgrade

### Install the latest stable release

Run this in a terminal on Linux or macOS with `curl`, `jq`, `tar`, `gzip`,
`cosign` (3.x) and either `sha256sum` or `shasum`. No checkout, sudo, Ruby or Zig is needed.
You can [review the installer](https://github.com/xentek/homezick/blob/main/installer.sh)
first, or save it and run `sh installer.sh`.

```sh
curl -qfsSL --proto '=https' --proto-redir '=https' https://xentek.github.io/homezick/installer.sh | sh
```

The installer prefers `~/.local/bin/homezick` and can offer `~/bin` if
it's already on PATH. It reports which commands your shell will find.
Follow its PATH advice and restart your shell to clear cached commands.
It leaves shell profiles and castle stores untouched.

Prompts use `/dev/tty` and default to no. Without a terminal only a fresh
install at a vacant destination can proceed. Replacing a recognized
Homezick binary, adding a relative `~/.local/bin/homesick` symlink and
removing the active Homesick gem are separate choices. Existing shims,
unrelated files and symlinks stay in place.

The shim runs Homezick, which supports only part of the Ruby CLI. If you
keep both commands, PATH order decides which `homesick` runs. To remove
the gem later, select the intended Ruby environment, run
`gem uninstall homesick` and, if you use rbenv, run `rbenv rehash`.

Install Cosign using a trusted package manager for your platform, such as
Homebrew (`brew install cosign`) on macOS or Linux. Other Linux installation
methods are documented in the [Cosign installation guide](https://docs.sigstore.dev/cosign/system_config/installation/).
Use the package manager's authenticated distribution or independently verify
the upstream Cosign release before trusting it.

Starting with v0.17.0, releases contain a Sigstore bundle for
`SHA256SUMS`. The installer verifies the certificate issuer, exact
Homezick CI workflow and release tag before trusting any archive checksum.
It fails if Cosign, the signature or verification is unavailable.
For v0.16.1 and earlier, use the manual archive instructions with the
historical checksum-only verification. The current installer requires
a valid signature for every installation.

Release signing authenticates the checksum manifest and thereby the
archive. The initial installer script is still code downloaded over HTTPS.
Review it before executing it, using a copy from a trusted revision.

## How castles work

A *castle* is a Git repository containing the files you want in your home
directory. For example, a castle named `work` might contain

```text
work/
├── .homezick_subdir
└── home/
    ├── .vimrc
    └── .config/
        └── nvim/
            └── init.lua
```

Put `.config` on its own line in `work/.homezick_subdir`. Running
`homezick link work` creates these symbolic links.

| File or directory in the castle | Link in your home |
| --- | --- |
| `work/home/.vimrc` | `~/.vimrc` |
| `work/home/.config/nvim` | `~/.config/nvim` |

The manifest keeps `~/.config` as a real shared directory so other
applications can keep their own settings there. Without the manifest,
Homezick would link the entire `.config` directory. Editing a linked
file edits the original inside the castle.

Both stores accept `.homezick_subdir` and Ruby's `.homesick_subdir` at the
castle root. When both exist, they must have identical contents for linking
and unlinking. Homezick prefers `.homezick_subdir`. Castle `.homesickrc`
files are ignored because executing Ruby hooks from a repository can run
arbitrary code on your machine.

## Castle locations

Homezick looks in `~/.homezick/repos` first. Only a missing castle allows
lookup in `~/.homesick/repos`. Unsafe or unreadable paths stop the command.
If a name appears in both places, Homezick shows both paths and refuses
to link, unlink, update or remove that castle. Adding a name already in either
store also fails. Only `homezick migrate` moves castles or renames their manifests.

The examples below use the new store. For a legacy castle, use its
existing path under `~/.homesick/repos` when running Git directly.

## Manual installation and source builds

### Install manually

Choose the [latest stable release](https://github.com/xentek/homezick/releases/latest).
You can also [build from source](#build-and-try-it).
The [full releases page](https://github.com/xentek/homezick/releases) includes
release candidates and builds with metadata.

Releases through [v0.6.0](https://github.com/xentek/homezick/releases/tag/v0.6.0)
use the old archive prefix and executable name `homesick`. If you only see
those archives, build from source for the renamed command.

Download `SHA256SUMS`, `SHA256SUMS.sigstore.json` and the matching archive into an empty directory.
In the table, `<tag>` includes the leading `v` and any version suffix.

| System | `uname -m` | Archive |
| --- | --- | --- |
| Linux | `x86_64` | `homezick-<tag>-linux-x86_64.tar.gz` |
| Linux | `aarch64` | `homezick-<tag>-linux-arm64.tar.gz` |
| macOS Intel | `x86_64` | `homezick-<tag>-macos-x86_64.tar.gz` |
| macOS Apple silicon | `arm64` | `homezick-<tag>-macos-arm64.tar.gz` |

For v0.17.0 and newer, authenticate the manifest first. Set the exact
release tag you downloaded (including any suffix).

```sh
tag=v0.17.0
cosign verify-blob SHA256SUMS --bundle SHA256SUMS.sigstore.json \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity "https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/$tag"
```

Proceed only after successful verification. Older releases lack a signature
bundle, and their checksums provide integrity checks without publisher
authentication. Verify the checksum before extracting. The commands below expect one
archive in the directory. On macOS, use `shasum -a 256 -c`
in place of `sha256sum -c`.

```sh
archive=$(echo homezick-v*.tar.gz)
awk -v name="$archive" '$2 == name { print; count++ } END { if (count != 1) exit 1 }' SHA256SUMS > archive.sha256 &&
  sha256sum -c archive.sha256 &&
  tar -xzf "$archive" homezick &&
  ./homezick version
```

Check that the version matches the tag. To install or upgrade, copy the
verified executable into a directory on your PATH. Confirm replacement
only if the existing file is the Homezick binary you intend to upgrade.

```sh
mkdir -p "$HOME/.local/bin"
cp -i homezick "$HOME/.local/bin/homezick"
export PATH="$HOME/.local/bin:$PATH"
homezick version
```

Add the export to your shell profile to keep it across sessions.

### Check the installed version

Run `homezick version` to print the program name and full tag embedded at
build time, including any prerelease or build suffix such as `v1.2.3-rc.1+build.2`. It works offline
without Git, a checkout or `HOME`. It accepts no positional arguments.

### Build and try it

Use Zig 0.17.1 on Linux or macOS. From the repository root, run

```sh
zig build -Doptimize=ReleaseFast
./zig-out/bin/homezick version
# homezick v0.0.0
./zig-out/bin/homezick help
```

To install the binary for your user, first check that the destination is
free. The following commands prompt before replacing an existing file.

```sh
mkdir -p "$HOME/.local/bin"
cp -i zig-out/bin/homezick "$HOME/.local/bin/homezick"
```

Include `$HOME/.local/bin` in your `PATH` to run `homezick` from any directory.

## Manage your dotfiles

The following commands use a castle named `work`. Substitute your own repository URL and castle name.

## Add a castle

Use `homezick add <git-repo> [castle]`. Install Git
on your PATH and set `HOME` to an absolute directory. Homezick uses your existing Git
authentication and transport settings.

```sh
homezick add https://github.com/example/dotfiles.git
homezick add ../dotfiles.git work
```

The first example uses Git's default name and creates
`~/.homezick/repos/dotfiles`. The second resolves the local path from
the directory where you ran Homezick and stores the checkout in
`~/.homezick/repos/work`. The alias `homezick clone` takes the same arguments.

Choose a single directory name without a leading dash. The names `.`, `..`
and `.git` are reserved. Homezick refuses existing destinations, even empty
directories and symlinks. Both stores and their `repos` directories must
be real directories.

Adding a castle leaves its `.homesickrc` untouched and creates no links.
Use `homezick link` as a separate step.

## Link a castle

Use `homezick link <castle>`. Review the castle's `home/` and subdirectory
manifest before linking. Homezick ignores `.homesickrc` and leaves existing
links to the same entries in place.

```sh
homezick link work --dry-run
homezick link work
```

To share a directory, put its path relative to `home/` on a line in
`~/.homezick/repos/work/.homezick_subdir`. For example, listing `.config`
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

## List castles

Run `homezick list` to see both stores in one table, sorted by name.
The columns show the name, Git remote, absolute path and migration status.
Homezick prefers `origin`, falling back to the first configured remote.
It omits URL user information, query strings and fragments. A castle
without a remote shows `(none)`. If Git cannot read the configuration,
the remote shows `(unavailable)`. Listing never fetches or creates directories.

Castles in the old store or with an old manifest are marked `legacy`.
The warning is yellow on a terminal unless `NO_COLOR` is set. Redirected
output has no color. A name or manifest collision, unsafe metadata or
an external Git directory shows as `blocked`. This is a preliminary
check. Listing never moves files or changes links.

Give a name to print just the selected absolute path and a newline.
This works without Git, including when the path contains spaces.

```sh
homezick list work
cd "$(homezick list work)"
```

If the name occurs in both stores, the new store comes first in the table.
A named lookup selects that copy and warns on stderr. A missing castle
returns a nonzero status with an error on stderr. In scripts, check the
status before changing directories.

```sh
castle=$(homezick list "my work") && cd "$castle"
```

## Open a shell in a castle

Run `homezick open work` to start an interactive shell in the root of
the `work` castle. Type `exit` to return to your original shell.
`homezick cd work` is an alias for the same command.

```sh
homezick open --dry-run work
homezick open work
```

Set `SHELL` to an absolute executable path such as `/bin/zsh`, without
arguments. Homezick launches it directly with `-i` and returns its exit
status. Your normal shell startup settings apply. Homezick ignores
castle hooks. A dry run prints the shell and directory without starting it.

A child shell cannot change its parent's working directory. To stay
in your current shell and change directories there, use
`cd "$(homezick list work)"`.

## Update a castle

Use `homezick update <castle>` with a version of Git that supports
`git fetch --porcelain`. The castle must be a Git working tree with a
checked-out branch tracking exactly one branch on `origin`.

```sh
homezick update work
```

Homezick checks for local changes, fetches the tracked branch and
compares the exact fetched commit with the local branch. Fetching may
refresh remote-tracking metadata even when the update stops.

- **Already current** — the command succeeds without changing the checkout.
- **Behind** — Homezick rechecks the branch, tracking configuration and
  working files, then fast-forwards to the fetched commit.
- **Ahead or diverged** — Homezick refuses the update, even if Git could
  merge the changes automatically.

Staged, unstaged, untracked or conflicted files, dirty submodules and
unfinished Git operations block the update. Homezick also refuses hidden
index changes such as `skip-worktree` or `assume-unchanged` entries and
checks for ignored files an update could overwrite.

`homezick pull` is an alias for `homezick update`. Neither command creates a
merge commit, rebases, stashes, pushes or changes your links. Existing
symlinks reflect changes to their targets. Run `homezick link work` to
link new entries and review stale links if the castle layout changed.

If an update stops, inspect the castle directly before retrying.

```sh
cd ~/.homezick/repos/work
git status
git branch -vv
```

Use Git directly inside the castle for commits, pushes and conflict resolution.

## Unlink a castle

Use `homezick unlink <castle>`.

```sh
homezick unlink work
```

Homezick uses the same `home/` and subdirectory manifest as `link`.
It removes a symlink only when its absolute or relative target matches
the corresponding entry in this castle. For example, it removes a link
from `~/.vimrc` to `~/.homezick/repos/work/home/.vimrc` and leaves the
castle file intact.

Real files, directories, shared parents and links to other castles stay
in place. Homezick reports skipped paths, including missing destinations
and links it cannot verify. You can run `unlink` again safely. It stops
if a shared parent is a symlink or a removal fails.

Unlink before moving or deleting entries in the castle or changing
the manifest. Homezick checks only the current layout. It leaves
stale links outside that layout for you to review.

## Remove a local castle

**Removal deletes the local checkout, including its Git metadata.**
Back up anything you need first, including custom Git configuration and
hooks. To keep the checkout and remove only its links, use `unlink`.

```sh
homezick remove work --dry-run
homezick remove work
```

The preview checks local files and cached Git refs offline. A real removal
also reads live refs from `origin` without fetching or changing the remote.
Homezick shows the absolute checkout path and the matching links. Type
`yes` or `y` and press Enter to confirm. Any other answer, including EOF,
cancels. Quiet mode keeps the plan and prompt visible. `--force` is rejected.

Homezick requires a clean, standalone full clone with an upstream on
`origin`. Local branches must match their same-named tracking refs.
Branches, tags and cached origin refs must match the live remote. Even a
checkout behind its remote can fail this check. Removal also stops for
ignored or untracked files, hidden index entries, stashes, unreachable
objects, unfinished Git operations, submodules or linked worktrees.

If removal stops, inspect the checkout before deciding what to back up.

```sh
git -C "$(homezick list work)" status --ignored
git -C "$(homezick list work)" branch -avv
git -C "$(homezick list work)" stash list
```

After confirmation Homezick checks the checkout and links again. Only
links to the castle's current entries are removed. Shared directories,
unrelated files and other symlinks stay in place. If an unlink fails,
Homezick stops and reports how many links it removed. The checkout stays
available so you can inspect it and use `homezick link work` to restore
missing links.

## Create a castle

Run `homezick new work` to create
`~/.homezick/repos/work/home/.homezick-example` and initialize Git at the castle
root. The placeholder contains one line.

```text
# replace this file with one or more dotfiles or directories.
```

Try linking the example before adding your own dotfiles.

```sh
homezick link work
ls -l ~/.homezick-example
cat ~/.homezick-example
homezick unlink work
```

Unlinking removes the symlink and keeps the example in the castle.
Replace it with one or more dotfiles or directories, then link again.
For example, put your Vim configuration in `home/.vimrc`. The `new`
command creates no README, commit, remote or links.

### Share a directory

Use `--subdir` when creating a castle to share `.config`. The following
example creates a new castle called `editor`.

```sh
homezick new editor --subdir
mkdir ~/.homezick/repos/editor/home/.config/nvim
homezick link editor
```

The placeholder goes in `home/.config/.homezick-example` instead of directly
under `home/`. The castle's `.homezick_subdir` records `.config`. The `link` command
creates symlinks for `~/.config/.homezick-example` and `~/.config/nvim`.
It creates `~/.config` as a private directory if missing and keeps
existing siblings in place.

Use `--subdir=.local` to choose another hidden directory. Supply one
directory name starting with a dot. Homezick creates the scaffold
directories with owner-only access (`0700`) and the placeholder and
manifest with mode `0600`. Existing directory permissions are unchanged.

### Choose an external location

```sh
homezick new work ~/src
```

The optional path is the **parent** directory, so this creates
`~/src/work`. The alias `homezick generate` also takes a castle name and
optional parent. Ruby Homesick's `generate` takes a single path instead.
Missing parent directories are created. Existing destinations, symlinked
parents and `..` components are refused. Use `--dry-run` to preview first.

External repositories are outside managed discovery. After committing
your files with Git, run `homezick add ~/src/work work` to clone the
committed contents into the managed store.

## Migrate legacy castles

Migration is optional. Keep the old layout if you still use Ruby Homesick.
Save a preview before migrating, especially if you have several castles.

```sh
homezick migrate --dry-run
homezick migrate
```

Review the plan for **all castles** and type `yes` to proceed. Even with
`--quiet`, Homezick asks before making changes. It checks the plan again,
moves each legacy checkout from `~/.homesick/repos` to `~/.homezick/repos`
and renames root-level `.homesick_subdir` files in both stores to
`.homezick_subdir`. It leaves rc files alone. Only links that already
point to their matching castle entries are retargeted, including links
inside shared directories. Replacement links use absolute paths.
Unlinked entries stay unlinked. A completed rerun does nothing.

Resolve name collisions and duplicate manifests (even identical copies)
before retrying. Unsafe paths, linked worktrees and moves across filesystems
also block migration. Avoid editing castles or links while it runs.

**Renaming a tracked manifest changes Git status** and can break compatibility
with Ruby Homesick. Homezick preserves the index and local edits. It never
stages, commits or pushes during migration. Review each affected checkout
with `git -C "$(homezick list work)" status --short`, replacing `work` with
the castle name. Expect a deleted old manifest and an untracked new file
unless Git ignores it.

### Recover an interrupted migration

On failure Homezick tries to undo completed steps in reverse order. After
a crash or a reported rollback failure, compare `homezick list` with the
preview. Check affected links with `readlink`. If a checkout moved while
some links still point to its old location, move that checkout back to its
original **vacant** path before retrying. Links already pointing to the new
location will work again after the move. If a link is missing, inspect
`.homesick-replace-*` backups in its parent directory and restore the
matching symlink to its vacant name. Never overwrite an existing entry.
Run `homezick migrate --dry-run` again and verify the remaining changes.

## Diagnose your installation

Run `homezick doctor` when setting up a machine or troubleshooting an
existing installation. It reports the installed version and executable,
PATH resolution, HOME, both castle stores, shared directory layout,
Git capability, SHELL, installer tools, and optional Ruby Homesick
compatibility. You can also invoke the executable by its full path
if `homezick` is missing from PATH.

```sh
homezick doctor
homezick help doctor
```

The checks are local and read-only. Doctor runs bounded diagnostic commands
for Git, Cosign and the active RubyGems executable when available on PATH.
It leaves castle contents, Git state and links alone. It does not fetch
remote refs or determine whether a checkout can safely update or be removed.
Optional installer tools and Ruby compatibility produce informational
messages or warnings. Missing Git, an invalid shell, conflicting castles,
unsafe layouts or a shadowed Homezick executable are actionable problems.
Missing castle stores on a fresh machine are normal.

The report goes to stdout, including in quiet mode. Exit status 0 means
no actionable problem was detected, 1 means there is a problem or an
incomplete check, and 2 means invalid usage. Warnings alone exit 0.

## Get help

Run `homezick help` to see the command list. Give a command
name to see its usage, examples, flags and common errors.

```sh
homezick help
homezick help add
homezick help update
```

Homezick accepts `clone` for `add`, `generate` for `new`, `pull` for `update`,
`show_path` for `list`, `cd` for `open` and both `destroy` and `rm` for `remove`.
Each alias uses the same arguments and help page as its command.
For example, `homezick help clone` shows the `add` page.

### Working directly with Git

Homezick intentionally leaves `push`, `commit`, `track`, `diff` and `status`
unsupported. Run `homezick open work` to enter the castle, then use Git
directly. For example, review staged changes with `git diff --cached`
before running `git commit`.

Use `homezick help track` for an example of moving a dotfile into a castle
and linking it back. Invoking any of these five commands directly prints
guidance on stderr and exits with status 2. Homezick never runs the
suggested commands for you.

### Disabled execution commands

Ruby Homesick ran user-supplied commands in one castle with `exec` or
across all castles with `exec_all`. Its `rc` command evaluated Ruby from
a castle’s `.homesickrc`. Homezick disables all three, including with
`--force` or `--dry-run`. Use `homezick help rc` for guidance.

For repeatable setup, review the steps you need and put them in a wrapper
script you control. Have the script call Homezick explicitly.

## Runtime options

Place flags before or after the command or its arguments. Write each flag
separately. Use `--` to end option parsing. Aliases take the same options.

`-q` or `--quiet` hides routine messages. Help, version output, previews,
prompts, errors and safety warnings remain visible.

Use `-d` or `--dry-run` with `add`, `new`, `open`, `link`, `unlink`, `update`,
`remove` or `migrate` to print a plan without changing files, links or Git state. Previews never prompt.

```sh
homezick -d add https://github.com/example/dotfiles.git work
homezick link work --dry-run --force
homezick --quiet unlink work -d
homezick update --dry-run work
```

An add preview checks an explicit destination. Repository access and
Git's choice of a default name remain unverified until cloning. An update
preview checks the local checkout and tracking configuration. It cannot
predict remote changes or guarantee a fast-forward without fetching.

### Link conflicts

By default `link` asks before replacing a conflict. These options apply
only to `link`.

- `-s` or `--skip` keeps conflicting entries and continues.
- `--no-skip` cancels an earlier `--skip` and restores prompting.
- `-f` or `--force` accepts replacements without prompting.
  **Replacing a directory deletes its contents.** Preview first.
  Unsafe parents and duplicate castles still stop the command.

Options are processed in order. Leaving force and skip active together
is a usage error. Unsupported combinations exit with status 2 before
the command runs.

### Compatibility with older flags

Use `homezick version` for scripts. The standalone `-v` and `--version`
print the same version but also warn on stderr that they are deprecated.
Replace `-p` or `--pretend` with `--dry-run`. Homezick rejects those old
spellings and the removed `--no-pretend`, `--skip-pretend`, `--skip-skip`
and `--skip-quiet` flags with status 2.

## Further reading

Read the [Homezick website](https://xentek.github.io/homezick/) for the
installation and command guides, or [Contributing](CONTRIBUTING.md) for
developer setup, Taskfile commands, tests, coverage and release procedures.

## License

[MIT](LICENSE)
