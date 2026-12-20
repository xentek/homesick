# Homesick

Homesick is a small Zig CLI for managing dotfiles. Each dotfiles repository is
called a *castle* and lives under `~/.homesick/repos`.

**Homesick is in development.** You can check the version and view the
command list. Castle commands exit with an error and leave your files alone.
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

Run `homesick help` to see the command list. In the development build,
give a command name to see its usage, examples, flags and common errors.

```sh
homesick help
homesick help add
homesick help update
```

The development build accepts `clone` as an alias for `add` and `pull` as an
alias for `update`. Both spellings use the same arguments and help page.
For example, `homesick help clone` shows the `add` page. The v0.1.0 release
and earlier support only the help overview.

## Planned commands

Commands marked `[planned]` exit with an error without changing any files.

| Command | Purpose |
| --- | --- |
| `homesick add <git-repo> [castle]` | Clone a repository using Git's default name or a name you choose. |
| `homesick link <castle>` | Link entries from the castle's `home/` into your home directory, prompting on conflicts. |
| `homesick unlink <castle>` | Remove links belonging to the castle. |
| `homesick update <castle>` | Fast-forward a clean castle with no local commits ahead of its upstream. |

The [roadmap](https://github.com/xentek/homesick/issues/1) covers compatibility
with Ruby Homesick's castle layout and `.homesick_subdir`. Homesick will ignore
`.homesickrc` files. Use Git directly inside the castle for commits and pushes.

## Development

```sh
zig fmt --check build.zig src
zig build test
```

The test step runs Zig unit tests and a shell smoke test with a disposable
home directory. Release builds take the annotated tag as a build option,
for example `zig build -Doptimize=ReleaseFast -Dtag=v0.0.0`.

See [Contributing](CONTRIBUTING.md) for the PR workflow, local CI checks
and Linux line coverage instructions. The coverage target is at least 70%.

## Maintainer releases

Squash merge via a PR, wait for CI on `main`, then push one annotated
`vX.Y.Z` tag per commit. GitHub Actions repeats the checks, tests all four
archives on native runners and publishes them with SHA-256 checksums.
Only plain versions become Latest. See the [tagging and retry instructions](CONTRIBUTING.md#publish-a-release).

## License

[MIT](LICENSE)
