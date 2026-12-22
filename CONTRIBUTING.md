# Contributing to Homezick

## Git workflow scope

Users manage their own repository and staging decisions inside
`homezick open <castle>`. Homezick intentionally leaves push, commit,
track, diff and status unsupported — you already have `git` on your PATH.
See [Unsupported commands](https://xentek.github.io/homezick/commands/unsupported/)
for the full rationale. Requests and pull requests to implement these
commands will be closed as wontfix. Improvements to the guidance are welcome.

## Disabled execution commands

Homezick excludes `exec`, `exec_all` and `rc`. Running caller-supplied
commands in checkouts or evaluating repository hooks can execute code
outside the user's control. Issues and PRs to implement these commands
will be closed. Keep diagnostics independent of arguments and castle files.

## Unsupported commands

Homezick intentionally does not implement `push`, `commit`, `track`, `diff`,
and `status`. These are Git operations best handled directly. See
[Unsupported commands](https://xentek.github.io/homezick/commands/unsupported/)
for the full rationale and the recommended workflow using `homezick open <castle>`
followed by `git` commands.

Issues and pull requests to add any of these commands will be closed as
wontfix. If you have feedback on the philosophy or want to discuss a specific
use case, open an issue with the `discussion` label rather than a feature
request.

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

The tag run rebuilds the exact revision and tests every archive. Starting
with v0.17.0, a dedicated job signs SHA256SUMS with Cosign keyless signing
and GitHub Actions OIDC. The publisher verifies the bundle against the
exact tag and CI workflow identity before uploading the bundle with the
archives and generated notes. Only the signing job has signing OIDC
permissions. The Pages deployment job uses OIDC for deployment. It downloads the assets again, verifies checksums and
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

Install [Task](https://taskfile.dev/docs/installation) (3.55.0 is tested in
CI), Git, Python 3 and the Zig version in `.zigversion`. When upgrading
Zig, update the Linux archive checksum in the CI workflow too.

The Taskfile uses standard POSIX shell utilities. The installer fixtures
also require `jq`, `tar`, `gzip` and `sha256sum` or `shasum`. Local
packaging uses Bash. Linux coverage requires kcov with process tracing
permission. Hugo is needed only for site development. Install these
developer tools separately using your package manager.

Run these tasks from the checkout.

| Task | Purpose |
| --- | --- |
| `task init` | Fetch application dependencies when a package manifest exists. Homezick currently has no external Zig packages. |
| `task build` | Clean and build the Debug executable. |
| `task test` | Run Zig unit tests, CLI smoke tests, release policy, installer and Taskfile tests. |
| `task coverage` | Measure application line coverage on Linux with kcov. |
| `task release` | Clean and build the ReleaseFast executable. |
| `task package` | Build local unsigned archives and SHA-256 checksums. |
| `task clean` | Remove `zig-out/bin/homezick`. Build caches and existing packages remain available. |
| `task info` | Show all three resolved Taskfile variables as name=value. |
| `task lint` | Check Zig formatting. |

Build and release clean first, including when Zig is unavailable or the
build fails. Task reports a missing external tool with a precondition
message. Clean refuses symlinked output directories.

`TAG` defaults to `v0.0.0`, `DIST_DIR` to `zig-out/dist`, and
`PACKAGE_TARGETS` to `auto`. Set these through environment variables
or override them on the Task command line. Use an unused destination for
each packaging run. For example

```sh
task build TAG=v0.18.0-dev.1
task package TAG=v0.18.0-dev.1 DIST_DIR=zig-out/dist-dev PACKAGE_TARGETS=native
task info TAG=v0.18.0-dev.1
```

For local packaging, `auto` tries all four supported targets. If a build
fails it prints the build failure and retries the native target in a
separate staging area. Choose `all` to require all four targets, `native`
for just the current machine, or a specific target (`linux-x86_64`,
`linux-arm64`, `macos-x86_64`, or `macos-arm64`). CI uses strict
four-target packaging. Local archives are for manual testing and do
not have the attestations or signature bundles of published releases.

The underlying commands remain available for debugging.

```sh
bash tests/subjects.sh 'chore: update tooling' origin/main HEAD
zig fmt --check build.zig src
zig build
zig build test --summary all
python3 -B tests/release.py
python3 -B tests/installer.py
```

Substitute the actual PR title and target branch. GitHub Actions runs these
checks on PRs into any branch and repeats the build and tests on pushes to main.

To rehearse strict packaging, use a fresh output directory. This builds
all four archives and tests the one matching the current machine.

```sh
task package TAG=v0.0.0 DIST_DIR=zig-out/dist PACKAGE_TARGETS=all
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
task coverage
```

This builds debug binaries with LLVM for kcov's line mapping. It combines
unit and smoke test hits by file and line under `src/`. Keep inline Zig tests
between `// LCOV_EXCL_START` and `// LCOV_EXCL_STOP` comments. Put external
test helpers under `tests/`. Generated files and dependencies stay outside
`src/`. Only executable lines emitted by the compiler can be measured.

The report lists totals and missed lines in the log and GitHub job summary.
Coverage below 70% triggers a warning. Failed tests and missing, empty or
unreadable coverage data fail CI.

## Static analysis and SBOM evidence

The [Zig scanner evaluation](docs/security/static-analysis.md) records the
comparison of Zwanzig, ZLint and Ephor, including reproducible fixture
commands and native report samples. Production scanner integration, manual
SBOM generation, and signed release evidence are tracked in #59.

## Verify release security artifacts

Each tagged release includes three security artifacts alongside the four
target binaries:

- `zwanzig-project.sarif` — Zwanzig 0.18.0 SARIF 2.1.0 scan of `src/` and
  `build.zig` using the selected security rule set.
- `sbom.json` — CycloneDX 1.7 SBOM covering the root application component
  and the Zig toolchain (Homezick has no third-party dependencies).
- `evidence-index.json` — Machine-readable index with tag, commit SHA,
  scanner versions, rule selection, artifact digests, known limitations
  and Cosign verification instructions.

All artifacts are included in `SHA256SUMS` and signed with Cosign keyless
signing. To verify after downloading a release:

```sh
sha256sum --check SHA256SUMS
cosign verify-blob SHA256SUMS --bundle SHA256SUMS.sigstore.json \
  --certificate-oidic-issuer https://token.actions.githubusercontent.com \
  --certificate-identity "https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/<TAG>"
```

A signed scan report authenticates its contents and provenance; it does not
guarantee an absence of vulnerabilities. See
[evidence-index.json](https://github.com/xentek/homezick/releases/latest/download/evidence-index.json)
for the full list of limitations for each release.

## Preview and publish the site

Use Hugo **0.172.4** from the repository root. No theme package or Node
build is required. Start the local preview and open the project URL that
Hugo prints, including the `/homezick/` prefix.

```sh
hugo server --source site --baseURL http://localhost:1313/homezick/
```

Run the same build and navigation checks as CI before opening a PR.

```sh
hugo --source site --minify --panicOnWarning
python3 -B tests/pages.py
```

Edit Markdown in `site/content/`. Use `commands/link.md` and
`site/layouts/commands/page.html` as the sample command and template.
The adaptive SVGs in `site/static/images/` come from
[#38](https://github.com/xentek/homezick/issues/38). The outlined Russo
One lettering credits Jovanny Lemonad under the
[SIL Open Font License 1.1](https://github.com/google/fonts/blob/main/ofl/russoone/OFL.txt).
Hugo mounts the repository's `installer.sh` directly at the site root.
Leave generated files in the ignored `site/public/` directory.

### Deployment

In **Settings → Pages**, use **GitHub Actions**. In **Settings → Environments
→ github-pages**, select deployment branches and tags and allow the tag
pattern `v*.*.*` only. The release checks enforce annotated SemVer tags
on the first-parent history of main. The site job checks out that exact
revision, verifies ancestry and builds with the configured Pages base URL.

PRs and main pushes build and check the site without uploading or deploying.
After a tag's release publishes successfully, Actions uploads the site
artifact and serializes deployments to `https://xentek.github.io/homezick/`.
Only the deployment job receives Pages write and OIDC permissions.
A prerelease can publish documentation. The installer always selects
GitHub's stable Latest release.

If publication succeeded but Pages failed, open the tag's Actions run and
choose **Re-run failed jobs**. Avoid rerunning the successful release job
or moving a tag. Check that no newer site has shipped before retrying an
older deployment. For stale content, wait for caches to refresh and rerun
the verification job. From the tagged checkout, `python3 -B tests/pages.py
--live` checks the public navigation, assets and exact installer bytes.
CI then runs the verified script in an empty home and compares its binary
version with Latest. Wait for that check before promoting the public
installer URL.
