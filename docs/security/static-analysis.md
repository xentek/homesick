# Zig source analysis evaluation

Evaluated for #57 on 2026-12-21 against Homezick commit
`316a817654de4a3d900743a5787fc578c068b596d5b3b1c5019d8e273878cdd9`
(the Taskfile merge), using Zig 0.17.1 on Linux x86_64. The goal is security
evidence with a manageable review burden. The 14 source modules and
`build.zig` include the inline Zig unit tests. Shell and Python tests
are outside these Zig analyzers' scope.

## Recommendation

Adopt **Zwanzig 0.18.0 with its Zig 0.17.1 frontend** for #59.
Its native SARIF includes rule IDs, severity and relative source locations.
The security-focused rule selection below detected the double-free and
empty-catch fixtures with zero findings in the corresponding safe controls.
Start with advisory reporting. Re-evaluate other analyzers as their rules
and compiler compatibility evolve.

| Tool | Default project findings | Positive fixtures (6 defects) | Negative controls | Report |
| --- | ---: | ---: | --- | --- |
| Zwanzig 0.18.0 | 7 | 2 detected | 5 unused-decl style findings; none with selected rules | SARIF 2.1.0 |
| ZLint 0.11.0 | 33 | 1 detected | None | Newline-delimited JSON |
| Ephor 0.16.2 | 168 | 2 detected | 5 untested-function notes | Stream of JSON objects |

The fixture counts refer to the particular examples in [fixtures/](fixtures/).
They are observations on six deliberately small defects and their controls,
not a statistical estimate of recall or false-positive rate on arbitrary code.
Every tool parsed the project without observed parse errors. Ephor reported
15 parsed and zero skipped files; Zwanzig discovered 15 files, and ZLint
successfully printed an AST for each of the 15 files individually. See
[sample reports](samples/) for the exact diagnostics. All three returned
the same normalized project findings on a repeat run. None modified the
source snapshot.

## Tool qualification

| Tool and license | Source of the evaluated executable | Runtime on project | Notes |
| --- | --- | ---: | --- |
| [Zwanzig](https://github.com/forketyfork/zwanzig), MIT | Release v0.18.0, Linux x86_64 archive with embedded Zig 0.17.1 | 0.03 s | Prebuilt, 21 default rules, source/CFG analysis, configurable rule selection and inline suppressions |
| [ZLint](https://github.com/DonIsaac/zlint), MIT | Release v0.11.0, Linux x86_64 executable | under 0.01 s | Prebuilt, own semantic analysis, configuration and per-rule directives |
| [Ephor](https://codeberg.org/RhyosLabs/ephor), MIT | Tag v0.16.2, commit c08c828bf753312d6d25e54aaef70c9942e8d51d, ReleaseSafe build with Zig 0.17.1 | 0.10 s | Standalone build without third-party packages took about 46 s and 1 GiB peak compiler RSS; rule filtering and inline/file suppressions |

Runtime measurements are single warm local runs, excluding downloads and
installation. They are useful for comparing orders of magnitude, not a
runner performance guarantee. All three are practical on Linux x86_64 CI.
Zwanzig and ZLint published the tested binaries as mutable GitHub releases;
the downloaded files matched the SHA-256 digests recorded below. These
digests pin the bytes, but they are GitHub release metadata rather than
independently authenticated publisher signatures. Ephor's source was pinned
to its exact commit and built in an isolated cache. Its upstream documents
Minisign verification of release tarballs. The evaluation used the pinned
Git checkout and did not independently validate that release signature.
Ephor's normal integration modifies build files; the standalone build avoids
that dependency and leaves the evaluated Homezick source unchanged.

See the upstream [Zwanzig usage and suppression documentation](https://github.com/forketyfork/zwanzig/tree/v0.18.0/docs),
[ZLint rules and configuration](https://github.com/DonIsaac/zlint/tree/v0.11.0),
and [Ephor's pinned README](https://codeberg.org/RhyosLabs/ephor/src/tag/v0.16.2/README.md).

## Findings and signal quality

### Positive and negative controls

The fixtures are deliberately unsafe or safe source examples, respectively.
They are analyzed as text and never executed. Both are valid Zig syntax.

| Defect in positive.zig | Zwanzig selected rules | ZLint defaults | Ephor defaults |
| --- | --- | --- | --- |
| Allocation leak (line 5) | Missed | Missed | Missed |
| Double free (line 12) | store-violations-engine | Missed | ZA106 (error) |
| Unguarded optional unwrap (line 16) | Missed | Missed | Missed |
| Empty catch (line 24) | empty-catch-engine | suppressed-errors | ZA201 (warning) |
| Division on zero branch (line 28) | Missed | Missed | Missed |
| Unvalidated destructive path (line 35) | Missed | Missed | Missed |

Zwanzig's 13 default fixture diagnostics consist of eleven unused-declaration
findings and the two useful findings. Its selected rule set removes the
unused-declaration noise without removing either defect. ZLint catches the
empty catch and no additional defects in this sample. Ephor identifies both
useful defects but also prints 11 notes about public functions lacking tests,
including five negative-control functions. Its project report has zero
memory, error, null-safety, panic or concurrency findings under its defaults.

### Homezick project review

Zwanzig reported three swallowed-error warnings in `src/doctor.zig`
and four optional-unwrap warnings. Review each against the surrounding
code:

- doctor.zig:50 and :67 deliberately convert failed optional probes into
  missing/unverified outcomes with diagnostics at callers. These are
  expected error-handling patterns.
- doctor.zig:235 reduces an ownership-check error to false. This deserves
  review because an inaccessible destination can leave a doctor check
  incomplete. Track it for a targeted correctness review if reproducible.
- list.zig:171 and main.zig:179 are assertions inside tests. An unwrap
  failure there fails the test; they are not runtime security defects.
- migrate.zig:58 uses a path derived from internally planned store moves
  and manifest renames, with a directory component guaranteed by the plan.
- new.zig:92 reaches the unwrap only after the creation loop has supplied
  the directory handle. The preceding control flow establishes the invariant.

ZLint produced 24 no-print, five sort-imports and four unsafe-undefined
warnings. In a CLI, stderr diagnostics deliberately use `std.debug.print`
(for example castle.zig:63). Import ordering has no security impact.
options.zig:21 reserves an uninitialized operand array with a separate
count; add.zig:29 initializes only the used argv slice and excludes its
undefined tail. migrate.zig:22 and :27 pass uninitialized output structs
to system APIs and check the result before reading the fields. These
are reasonable review points but the evaluated warnings do not establish
a defect. ZLint did not add a distinct security finding.

#### ZLint as a general-purpose linter

An additional run with `-W all` enabled every available rule. It returned
exit 0 with 147 findings. The 114 additional warnings consist of 71 line
lengths, 28 inferred public error sets, 14 allocator-first parameter
conventions and one redundant `return try`. Explicit error sets can
make a reusable library's public API easier to review and stabilize.
Homezick is currently a standalone CLI whose internal modules often
propagate system errors, so enforcing explicit error sets everywhere
would add maintenance work. Allocator position and line length are
style preferences that the existing formatting check does not enforce.

ZLint also has promising correctness rules for dangling stack references,
invalid imports, discarded errors and capacity-bearing values returned
by copy. These checks did not add distinct findings on this revision
with every rule enabled. The [opt-in report](samples/zlint-all.jsonl)
captures that experiment. Keep ZLint available as a possible local
developer tool if those conventions become a project priority.

Ephor's 168 results break down into 117 line-length warnings, 30 complexity
findings, 13 duplication/passthrough warnings grouped under orphans, and eight
test-reachability notes. For example doctor.zig:27 is a 104-character
format string, link.zig:142 shares a small pattern with list.zig:127,
and open.zig:45 is a diagnostic helper called indirectly by the CLI tests.
Such findings may inform maintenance but are poor release security gates.
A separately tuned Ephor run may eventually add value, particularly if its
dynamic analysis adds coverage beyond our existing unit and smoke tests.
The current static comparison does not establish that value.

The unvalidated filesystem path fixture illustrates a shared blind spot.
These tools do not establish Homezick's path ownership, symlink, Git state
or destructive operation invariants. Continue testing those behaviors
directly, including disposable homes, failure regressions and manual
security review. A clean report is evidence of the checks performed only.

### Parse and process failure semantics

All tools were run on the intentionally malformed input
`pub fn bad( {`. Zwanzig returned 0 with an empty native SARIF report,
even though the file was discovered. ZLint returned 1 with a syntax-error
diagnostic. Ephor using `--fail-on=never` returned 0 but indicated one
AST parse skip in its summary. A scanner exit status by itself cannot
establish completeness.

On valid findings, Zwanzig returned 1 for both the project and the fixture
run. ZLint returned 0 for warnings and Ephor returned 0 in explicitly
advisory mode. All reports were parsed as structured data. Zwanzig's
native reports passed OASIS SARIF 2.1.0 schema validation. The scanner's
embedded schema URI points to an obsolete path, so use the pinned
[OASIS schema](https://github.com/oasis-tcs/sarif-spec/blob/main/sarif-2.1/schema/sarif-schema-2.1.0.json)
for validation. Sample outputs are unsigned research evidence, not release
reports. ZLint outputs one JSON object per line. Ephor emits a stream of
potentially multiline JSON objects on stderr; parse the stream rather
than assuming a single JSON document or one object per line.

## Proposed CI policy for #59

1. Pin Zwanzig and the project-matched frontend and verify its archive
   digest before execution. Use an isolated workspace/cache, limited
   runner permissions, and a bounded scan timeout. Record the exact
   Git commit, tool version, frontend, rule list, target, duration and
   exit status.
2. Enumerate source files explicitly, run Zig 0.17.1 `ast-check` on every
   file, and compare the Zwanzig discovered-file count with the inventory.
   Include `build.zig` and inline tests. Run positive and negative
   fixtures separately to check that the tool still detects the known
   defects. Treat malformed SARIF, unsupported frontends, parse failures,
   unexpected statuses and skipped/missing files as incomplete scans.
3. Use the following rule selection and retain the native SARIF. Keep
   other style and maintenance rules out of the required security scan.

   ```sh
   zwanzig --threads 2 --format sarif \
     --do store-violations-engine --do stack-escape-engine \
     --do divide-by-zero-engine --do slice-bounds-engine \
     --do optional-unwrap --do empty-catch-engine --do swallowed-error \
     --do deinit-lifecycle --do sentinel-alloc src build.zig
   ```

4. Initially report validated findings as advisory. Track the seven existing
   diagnostics with rule ID, file and source context, recording review
   decisions instead of suppressing them silently. Use documented narrow
   suppression directives only for reviewed cases with a reason. Prefer
   stable fingerprints over exact line numbers for baseline comparisons.
   Consider blocking only new, reproducible and manually confirmed defects
   after a few representative CI runs. Separate scanner failures from
   finding statuses in summaries and release evidence.
5. Upload native SARIF as an Actions artifact and optionally integrate
   GitHub code scanning for this public repository. Relative file paths,
   stable rule IDs and locations are present; the upload action can
   generate missing partial fingerprints. See
   [GitHub SARIF support](https://docs.github.com/en/code-security/reference/code-scanning/sarif-files/sarif-support).
   Actual ingestion is deferred to #59. Include validated SARIF and the
   scan metadata in the signed release evidence. A missing or incomplete
   required release report must be visible and handled by the release
   policy rather than represented as zero findings.

Defer ZLint and Ephor integration. Their useful fixture findings overlap
Zwanzig, while the default project reports add substantial low-value noise.
They remain reasonable optional local tools if further evaluation identifies
unique actionable checks. No scanner configuration is committed to the
production build in this evaluation.

## Reproduce the comparison

From the repository root, prepare an isolated tree and acquire the exact
tool releases. Use the local verified Zig 0.17.1 compiler.

```sh
evaluation_dir=$(mktemp -d)
mkdir "$evaluation_dir/source" "$evaluation_dir/tools" "$evaluation_dir/reports"
git archive 316a817654de4a3d900743a5787fc578c068b596d5b3b1c5019d8e273878cdd9 |
  tar -x -C "$evaluation_dir/source"
cp -R docs/security/fixtures "$evaluation_dir/fixtures"

gh release download v0.18.0 --repo forketyfork/zwanzig \
  --pattern zwanzig-v0.18.0-zig-0.17.1-linux-x86_64.tar.gz \
  --dir "$evaluation_dir/tools"
gh release download v0.11.0 --repo DonIsaac/zlint \
  --pattern zlint-linux-x86_64 --dir "$evaluation_dir/tools"
cd "$evaluation_dir/tools"
printf '%s\n' \
  '9870cd569e3380651c87e5107cc2dd7f341bf12eca8fcd155ef4cea94fc119f7  zwanzig-v0.18.0-zig-0.17.1-linux-x86_64.tar.gz' \
  '50f5c93f4a1e38a38a4d0aa5f86b79cbf092202bd52c5c570d775aa81b66280f  zlint-linux-x86_64' |
  sha256sum -c -
tar -xzf zwanzig-v0.18.0-zig-0.17.1-linux-x86_64.tar.gz
chmod +x zlint-linux-x86_64
git clone --depth 1 --branch v0.16.2 https://codeberg.org/RhyosLabs/ephor.git
test "$(git -C ephor rev-parse HEAD)" = c08c828bf753312d6d25e54aaef70c9942e8d51d
(cd ephor && ZIG_GLOBAL_CACHE_DIR="$evaluation_dir/ephor-cache" zig build -Doptimize=ReleaseSafe)
```

Check file parsing and record the result of each invocation, including
nonzero finding statuses. Use the default rules when reproducing the
initial project comparison.

```sh
cd "$evaluation_dir/source"
for file in src/*.zig build.zig; do
  zig ast-check "$file" || exit 1
  ../tools/zlint-linux-x86_64 --print-ast "$file" >/dev/null || exit 1
done
../tools/zwanzig --threads 2 --format sarif src build.zig \
  >../reports/zwanzig-project.sarif 2>../reports/zwanzig.stderr
echo $?
../tools/zlint-linux-x86_64 --format json --no-summary src build.zig \
  >../reports/zlint-project.jsonl
echo $?
EPHOR_NO_UPDATE_CHECK=1 ../tools/ephor/zig-out/bin/ephor check . \
  --summary --format=json --fail-on=never 2>../reports/ephor-project.json-stream
echo $?
cd "$evaluation_dir"
tools/zwanzig --threads 2 --format sarif fixtures >reports/zwanzig-fixtures.sarif
echo $?
tools/zlint-linux-x86_64 --format json --no-summary fixtures >reports/zlint-fixtures.jsonl
echo $?
EPHOR_NO_UPDATE_CHECK=1 tools/ephor/zig-out/bin/ephor check fixtures \
  --entry=fixtures/positive.zig --entry=fixtures/negative.zig \
  --summary --format=json --fail-on=never 2>reports/ephor-fixtures.json-stream
echo $?
```

Repeat the Zwanzig fixture and project runs using the selected rules above.
For the parser failure probe, create `invalid/broken.zig` containing
`pub fn bad( {` and pass `invalid` as the scan input. For Ephor use
`--entry=invalid/broken.zig` and inspect `summary.ast_skipped`. Use the
OASIS schema with a JSON Schema Draft 4 validator to validate native SARIF
(the evaluated schema's SHA-256 is
`c3b4bb2d6093897483348925aaa73af03b3e3f4bd4ca38cef26dcb4212a2682e`).

The [sample reports](samples/) preserve native output for the exact
evaluation revision, including the selected-rule fixtures and malformed
input probes.
