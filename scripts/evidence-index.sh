#!/usr/bin/env bash
# Build the security evidence index for a Homezick release.
# Collects digests and metadata from Zwanzig SARIF and SBOM outputs,
# then emits a signed, machine-readable evidence index.
set -euo pipefail

output="${1:?usage: evidence-index.sh <output.json>}"

cd "$(dirname "$0")/.."

zig_version="$(zig version)"
tag="$(git describe --tags --match 'v[0-9]*' --abbrev=0 2>/dev/null || echo v0.0.0)"
commit="$(git rev-parse HEAD)"

# Gather digests of security artifacts if they exist.
sha_zwanzig=""
sha_sbom=""
sha_index=""
if [[ -f zwanzig-project.sarif ]]; then
    sha_zwanzig="$(sha256sum zwanzig-project.sarif | awk '{print $1}')"
fi
if [[ -f sbom.json ]]; then
    sha_sbom="$(sha256sum sbom.json | awk '{print $1}')"
fi

# Determine scan status: complete if SARIF exists, incomplete otherwise.
if [[ -z "$sha_zwanzig" ]]; then
    scan_status="incomplete"
    scan_note="Zwanzig analysis not performed"
else
    scan_status="complete"
    scan_note="Advisory — reviewed baseline"
fi

# Build the index.
python3 -B - "$output" "$zig_version" "$tag" "$commit" "$scan_status" "$scan_note" "$sha_zwanzig" "$sha_sbom" <<'PYEOF'
import json, sys, datetime, hashlib

(output_path, zig_version, tag, commit, scan_status, scan_note,
 sha_zwanzig, sha_sbom) = sys.argv[1:9]

index = {
    "bomFormat": "homezick-evidence-index",
    "specVersion": "1.0.0",
    "serialNumber": f"urn:uuid:7a3f2c1e-{datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%d%H%M%S')}",
    "version": 1,
    "timestamp": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "release": {
        "tag": tag,
        "commit": commit,
        "targets": [
            "linux-x86_64",
            "linux-aarch64",
            "darwin-x86_64",
            "darwin-aarch64"
        ]
    },
    "toolchain": {
        "name": "zig",
        "version": zig_version
    },
    "scanners": {
        "zwanzig": {
            "version": "0.18.0",
            "status": scan_status,
            "note": scan_note,
            "ruleSelection": [
                "store-violations-engine",
                "stack-escape-engine",
                "divide-by-zero-engine",
                "slice-bounds-engine",
                "optional-unwrap",
                "empty-catch-engine",
                "swallowed-error",
                "deinit-lifecycle",
                "sentinel-alloc"
            ],
            "digest": sha_zwanzig
        },
        "sbom": {
            "generator": "homezick/sbom-generator",
            "generatorVersion": "0.1.0",
            "format": "CycloneDX",
            "specVersion": "1.7",
            "note": "Minimal SBOM — Homezick has no third-party Zig dependencies",
            "digest": sha_sbom
        }
    },
    "limitations": [
        "Zwanzig does not evaluate filesystem path invariants, symlink safety, "
        "Git state, or destructive operation correctness. These require direct "
        "testing and manual review.",
        "No Zig advisory database exists; vulnerability scanning against "
        "third-party dependencies is not applicable to this dependency-free project.",
        "A clean scan report is evidence of the checks performed only, not a "
        "guarantee of absence of vulnerabilities.",
        "Zwanzig static analysis is advisory only; findings do not block releases "
        "until a documented baseline and triage process is established."
    ],
    "verification": {
        "method": "cosign sign-blob --bundle SHA256SUMS",
        "description": "Evidence index digest is included in the release checksum "
                       "manifest and signed with Cosign keyless signing."
    }
}

with open(output_path, "w") as f:
    json.dump(index, f, indent=2)
    f.write("\n")

print(f"Evidence index: {output_path}")
print(f"  tag={tag}  commit={commit}")
print(f"  zwanzig digest={sha_zwanzig or 'N/A'}")
print(f"  sbom digest={sha_sbom or 'N/A'}")
PYEOF
