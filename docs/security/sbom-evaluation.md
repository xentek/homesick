# Zig SBOM and Dependency Vulnerability Scanning — Evaluation Report

## Scope

Evaluate tools that can produce meaningful SBOMs and dependency vulnerability reports for Homezick's Zig release binaries across all four supported targets.

## Project Context

- **Language**: Zig 0.17.1
- **Build system**: `build.zig` (no `build.zig.zon`)
- **Third-party Zig dependencies**: None — uses only the Zig standard library and system interfaces
- **Runtime dependencies**: Git, POSIX system calls
- **Binary**: Single `homezick` executable per target (linux-x86_64, linux-aarch64, darwin-x86_64, darwin-aarch64)

## Candidates Evaluated

### 1. cdxgen (CycloneDX Generator)

| Property | Detail |
|---|---|
| **Version** | v12.9.3 (Node.js ≤22), v13.11.0 (Node.js ≥24) |
| **Package** | `@cyclonedx/cdxgen` (v12), `@cdxgen/cdxgen` (v13+) |
| **License** | Apache-2.0 |
| **Maintainer** | CycloneDX project (OWASP) |
| **Zig support** | `zig` / `zon` project type — reads `build.zig.zon` |
| **Output format** | CycloneDX JSON (1.6, 1.7, 2.0) |
| **Transitive deps** | **Not supported** for Zig (marked `-` in project-type docs) |

**Test results (Homezick)**

| Version | Zig components | Total components | Notes |
|---|---|---|---|
| v12.9.3 | 0 | 7 (GitHub Actions only) | No Zig ecosystem support |
| v13.11.0 (auto-detect) | 0 | 7 (GitHub Actions only) | Requires `build.zig.zon` |
| v13.11.0 (`--type zon`) | 0 | 0 | No ZON file to parse |

**Test results (ZAT project — has `build.zig.zon`)**

| Version | Zig components | Notes |
|---|---|---|
| v13.11.0 | 0 | Even with a proper ZON file, Zig manifest analysis produced no components in testing |

**Assessment**: cdxgen v13+ declares Zig/ZON support but:
- Does not resolve transitive dependencies for Zig
- Requires a `build.zig.zon` file (Homezick has none)
- Did not produce Zig components even on ZAT which has a valid ZON file — possible bug or unimplemented manifest-analysis path for Zig in v13.11.0

**Verdict**: Not viable for Homezick without a `build.zig.zon`, and even with one the Zig manifest-analysis path appears non-functional in the tested version.

### 2. ZAT (Zig Audit Tool)

| Property | Detail |
|---|---|
| **Version** | 0.6.0 (stable) |
| **Source** | https://github.com/Zig-Sec/zat |
| **License** | MIT |
| **Stars** | 5 |
| **Zig requirement** | 0.17.1 |
| **Output formats** | CycloneDX JSON, Mermaid dependency graphs |
| **Dependencies** | Requires `build.zig.zon` + `build.zig` build-graph injection |

**Build attempt (Zig 0.17.1)**

Failed with multiple compilation errors:
- `error: no field or member function named 'linkLibC' in 'Build.Step.Compile'` — `linkLibC()` was renamed in Zig 0.17
- `error: member function expected 3 argument(s), found 2` — `b.modules.put()` signature changed in Zig 0.17

These errors come from ZAT's own third-party dependencies (`clap`, `uuid`), not just ZAT's code. The entire dependency tree is incompatible with Zig 0.17.1.

**Assessment**: ZAT is the most mature Zig-specific SBOM tool but cannot be built on Homezick's Zig 0.17.1 toolchain. It requires Zig 0.17.1 to run but its dependencies don't compile on it. This is a hard blocker.

**Verdict**: Not viable — incompatible with the project's Zig toolchain.

## Alternative Approaches

### Option A: Minimal manual SBOM (recommended)

Since Homezick has **no third-party Zig dependencies**, a meaningful automated SBOM would contain only:

- **1 root application component**: `homezick` (version, description, purl `pkg:generic/xentek/homezick`)
- **1 toolchain component**: Zig 0.17.1 (`pkg:generic/zig@0.17.1`)
- **System dependencies** (external, not embedded): Git, POSIX C library

This can be generated deterministically from Homezick's build metadata (`build_options.version`, Zig compiler version, build.zig contents) using a small script. The SBOM would be valid CycloneDX but would have no transitive dependency graph to speak of.

**Pros**:
- No external tool dependencies
- Fully reproducible and deterministic
- No compatibility issues
- Sufficient for a dependency-free project
- Can be signed and published alongside releases

**Cons**:
- Not automatically extensible if third-party Zig deps are added later
- Requires maintaining a small SBOM generator script

### Option B: Generate `build.zig.zon` and use cdxgen

Add a `build.zig.zon` file to Homezick declaring the project as a Zig package. This would:
- Enable cdxgen's Zig manifest analysis (once the Zig support bug is fixed)
- Allow future third-party dependency declarations
- Provide a path to transitive dependency tracking

However, this adds ceremony to a project that currently has no package manager needs, and the Zig support in cdxgen is still immature (manifest analysis only, no transitive resolution, tested as non-functional).

**Verdict**: Premature investment. The Zig SBOM ecosystem is still maturing.

### Option C: Skip SBOM for now

A dependency-free project has no supply-chain attack surface from third-party code. The only risk is the Zig toolchain itself, which is covered by the compiler's own security model. SBOMs provide the most value for projects with rich dependency graphs.

**Pros**:
- No overhead
- No premature decisions about tools and formats
- Focus can stay on the higher-impact static analysis (#57, #59)

**Cons**:
- Missing from security posture documentation
- May be expected by downstream consumers or compliance frameworks

## Vulnerability Scanning

All evaluated tools (cdxgen, ZAT) depend on dependency manifests for vulnerability matching. Without dependencies:

- **OSV-Scanner**: Requires a lockfile/manifest to match against advisory databases. Without Zig advisory databases and without a ZON file, results would be empty.
- **Grype**: Can scan binaries for known CVEs in embedded libraries. Homezick ships no embedded third-party libraries, so results would be limited to the Zig runtime components.
- **Zig standard library vulnerabilities**: No dedicated Zig advisory database exists. The Zig team handles security disclosures through their own channels, not through SBOM-matched advisories.

**Verdict**: Vulnerability scanning is not actionable for Homezick at this time.

## Recommendations

1. **Use Option A (manual SBOM)** — Generate a minimal, deterministic CycloneDX SBOM for Homezick. A simple script that reads the Zig compiler version and Homezick's build options, then emits a valid CycloneDX 1.7 document, is sufficient and has zero external dependencies.

2. **Skip vulnerability scanning** — There are no third-party dependencies to scan. Document this limitation and note that the Zig toolchain is the only dependency, covered by the compiler's own security model.

3. **Defer transitive dependency tools** — If Homezick later adopts third-party Zig packages (via `build.zig.zon`), re-evaluate cdxgen, ZAT, or other tools at that point. The Zig SBOM ecosystem is expected to mature significantly.

4. **Integrate SBOM into CI (Issue #59)** — The manual SBOM can be generated during the build phase and published as a release asset alongside the binaries and signed scan reports. Its digest can be added to the checksum manifest and signed via Cosign.

## Tools Summary

| Tool | Zig Support | Zig on 0.17.1 | ZON Required | Transitive | Verdict |
|---|---|---|---|---|---|
| cdxgen v13.11.0 | Yes (manifest) | Works | Yes | No | Not viable — Zig manifest analysis appears non-functional; ZON required |
| cdxgen v12.9.3 | No | N/A | No | N/A | No Zig support |
| ZAT 0.6.0 | Yes | **No** (build fails) | Yes | Yes | Not viable — compiler incompatibility |
| Manual script | Partial | N/A | No | No | **Recommended** for dependency-free projects |

---

*Evaluated 2026-12-21 against Homezick commit 10503a1 (v0.18.1).*
*Prepared as Issue #58 deliverable.*
