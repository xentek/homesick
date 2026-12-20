# Homesick

Homesick is a small Zig CLI for managing dotfiles. Each dotfiles repository is
called a *castle* and lives under `~/.homesick/repos`.

**v0.0.0 is a development stub.** You can check the version and view the
command list. Castle commands exit with an error and leave your files alone.
If you use Ruby Homesick, keep it installed and run this build by its full
path to avoid shadowing your existing command.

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

## Planned commands

| Command | Purpose |
| --- | --- |
| `homesick clone <git-repo> [castle]` | Clone a repository using Git's default name or a name you choose. |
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

## License

[MIT](LICENSE)
