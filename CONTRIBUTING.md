# Contributing to Homezick

## Git workflow scope

The Ruby commands `push`, `commit`, `track`, `diff` and `status` are
intentionally unsupported. Users manage their own repository and staging
decisions inside `homezick open <castle>`. Requests and pull requests to
implement these commands will likely be closed. Improvements to their
guidance are welcome.

## Disabled execution commands

Homezick excludes `exec`, `exec_all` and `rc`. Running caller-supplied
commands in checkouts or evaluating repository hooks can execute code
outside the user's control. Issues and PRs to implement these commands
will be closed. Keep diagnostics independent of arguments and castle files.

## From issue to merge

1. Start from an issue and create a branch. For v0.0.0, branch from and open
   PRs into `release/v0.0.0`. After the first release, use `main`.
2. Use `feat: implement add`, `fix: preserve existing links` or
   `chore: update tooling` as examples for every commit subject and PR title.
   Rebase to refresh your branch. Avoid merge commits.
3. Add Zig unit tests for changed behavior. Use disposable homes and local
   repositories for integration tests. Review the README on every change
   and keep installation, help and examples current.
4. Open a PR even for solo work. Link the issue, describe the change and
   record test results. Wait for CI, then squash merge using the PR title
   as the commit subject. Solo maintainers can review their own diff.
5. Squash the completed release branch into `main` through a PR. Give every
   new commit on `main` an annotated SemVer tag on that exact commit.

## Publish a release

Wait for the push workflow on main to pass. Start with `v0.0.0`. After that,
choose a new SemVer tag for each squash commit. Use a patch increment for
fixes and a minor increment for each completed command during 0.x development. Use
`-rc.1` for a candidate or `+build.2` for build metadata. Only a plain
`vX.Y.Z` becomes Latest. A prerelease suffix also sets the GitHub prerelease
flag. Metadata alone leaves that flag off.

Fetch and confirm the merged commit before tagging. Set `TAG` to the new version.

```sh
git fetch origin main
git log -1 --oneline origin/main
git tag -a "${TAG:?Set TAG first}" origin/main -m "Homezick $TAG"
git push origin "refs/tags/$TAG"
```

Push one tag at a time. Check the Actions run and the downloaded release
before merging the next PR. CI checks the first-parent history after the
initial repository commit. It reports an untagged main tip and blocks a
later release if an earlier tag is missing or duplicated. For a missed tag,
verify the commit and its successful main run, tag that SHA, then retry
the blocked run.

The tag run rebuilds the exact revision, tests every archive and publishes
with generated notes. It downloads the assets again, verifies checksums and
checks Latest. Confirm the [release page](https://github.com/xentek/homezick/releases)
and follow the README install steps on a clean system.

If a job fails before publication, fix transient errors and rerun the
failed jobs on the original tag. If an upload left an unpublished draft,
inspect it and discard only that incomplete draft before retrying.
An existing public release blocks creation. For a verification failure
after publication, download and check the published assets directly.
Never move a published tag or overwrite assets. Ship corrections through
a new PR and version.

## Run the checks locally

Use the Zig version in `.zigversion`. When upgrading it, update the Linux
archive checksum in the CI workflow too.

```sh
bash tests/subjects.sh 'chore: update tooling' origin/release/v0.0.0 HEAD
zig fmt --check build.zig src
zig build
zig build test --summary all
python3 -B tests/release.py
```

Substitute the actual PR title and target branch. GitHub Actions runs these
checks on PRs into any branch and repeats the build and tests on pushes to main.

To rehearse packaging on Linux, use a fresh output directory. This builds
all four archives and runs the one matching the current machine.

```sh
bash scripts/package.sh v0.0.0 zig-out/dist
bash tests/archive.sh v0.0.0 zig-out/dist
```

## Test castle updates

Use Python 3 and Git with `git fetch --porcelain` support. The update
scenarios run in `zig build test` and on the four unpacked release binaries.
To run them separately from the repository root, use

```sh
zig build
python3 tests/update.py ./zig-out/bin/homezick -v
```

Each case uses a temporary home, local bare origin and second working copy.
Only Git’s file transport is enabled. Refusal checks compare the branch,
commit, index entries, stash, working files and links before and after.

## Linux coverage

Use Python 3 and kcov 43 with permission to trace child processes. On Ubuntu
26.04 install them with `sudo apt-get install python3 kcov`, then run

```sh
zig build test -Dcoverage=true --summary all
```

This builds debug binaries with LLVM for kcov's line mapping. It combines
unit and smoke test hits by file and line under `src/`. Keep inline Zig tests
between `// LCOV_EXCL_START` and `// LCOV_EXCL_STOP` comments. Put external
test helpers under `tests/`. Generated files and dependencies stay outside
`src/`. Only executable lines emitted by the compiler can be measured.

The report lists totals and missed lines in the log and GitHub job summary.
Coverage below 70% triggers a warning. Failed tests and missing, empty or
unreadable coverage data fail CI.
