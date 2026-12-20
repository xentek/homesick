# Contributing to Homesick

## From issue to merge

1. Start from an issue and create a branch. For v0.0.0, branch from and open
   PRs into `release/v0.0.0`. After the first release, use `main`.
2. Use `feat: add clone`, `fix: preserve existing links` or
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
   For the first release, fetch the merged revision and verify it before tagging.

```sh
git fetch origin main
git log -1 --oneline origin/main
git tag -a v0.0.0 origin/main -m "Homesick v0.0.0"
git push origin refs/tags/v0.0.0
```

Release automation is tracked in [#5](https://github.com/xentek/homesick/issues/5).
Only plain `vX.Y.Z` tags should become Latest.

## Run the checks locally

Use the Zig version in `.zigversion`. When upgrading it, update the Linux
archive checksum in the CI workflow too.

```sh
bash tests/subjects.sh 'chore: update tooling' origin/release/v0.0.0 HEAD
zig fmt --check build.zig src
zig build
zig build test --summary all
```

Substitute the actual PR title and target branch. GitHub Actions runs these
checks on PRs into any branch and repeats the build and tests on pushes to main.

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
