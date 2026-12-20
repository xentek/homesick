#!/usr/bin/env bash
# Cross-compile on the same Linux host used by CI.
set -euo pipefail
tag=${1:?expected a version tag}
out=${2:?expected a new output directory}
mkdir -p "$(dirname "$out")"
mkdir "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for os in linux macos; do
    for arch in x86_64 aarch64; do
        zig build --prefix "$work" -Doptimize=ReleaseFast -Dtarget="$arch-$os" -Dtag="$tag"
        tar -czf "$out/homesick-$tag-$os-${arch/aarch64/arm64}.tar.gz" -C "$work/bin" homesick
    done
done
cd "$out"
sha256sum -- *.tar.gz > SHA256SUMS
sha256sum --check SHA256SUMS
