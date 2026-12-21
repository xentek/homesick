#!/usr/bin/env bash
# Generate a minimal CycloneDX 1.7 SBOM for Homezick.
# Homezick has no build.zig.zon and no third-party Zig dependencies;
# the SBOM contains only the root application component and the
# Zig toolchain that produced the binaries.
set -euo pipefail

output="${1:?usage: sbom.sh <output.json>}"

zig_version="$(zig version)"
repo="$(cd "$(dirname "$0")/.." && git rev-parse --show-toplevel)"
tag="$(cd "$repo" && git describe --tags --match 'v[0-9]*' --abbrev=0 2>/dev/null || echo v0.0.0)"
commit="$(cd "$repo" && git rev-parse HEAD)"
timestamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

python3 -B - "$output" "$zig_version" "$tag" "$commit" "$timestamp" <<'PYEOF'
import json, sys, datetime, uuid

output_path, zig_version, tag, commit, timestamp = sys.argv[1:6]

bom = {
    "bomFormat": "CycloneDX",
    "specVersion": "1.7",
    "serialNumber": f"urn:uuid:{uuid.uuid4()}",
    "version": 1,
    "metadata": {
        "timestamp": timestamp,
        "tool": {
            "vendor": "homezick",
            "name": "sbom-generator",
            "version": "0.1.0"
        },
        "component": {
            "type": "application",
            "name": "homezick",
            "version": tag,
            "description": "Zig CLI dotfiles manager — no third-party dependencies",
            "purl": "pkg:generic/xentek/homezick" + f"@{tag}",
            "suppliers": [
                {
                    "name": "Eric Marden"
                }
            ]
        }
    },
    "components": [
        {
            "type": "library",
            "name": "zig",
            "version": zig_version,
            "description": "Zig compiler and standard library used to build Homezick",
            "purl": f"pkg:generic/zig@{zig_version}",
            "properties": [
                {
                    "name": "cdx:toolchain",
                    "value": "true"
                }
            ]
        }
    ],
    "dependencies": [
        {
            "ref": "pkg:generic/xentek/homezick" + f"@{tag}",
            "dependsOn": [
                "pkg:generic/zig@" + zig_version
            ]
        }
    ],
    "vulnerabilities": []
}

with open(output_path, "w") as f:
    json.dump(bom, f, indent=2)
    f.write("\n")

print(f"SBOM: {output_path}  tag={tag}  zig={zig_version}  commit={commit}")
PYEOF
