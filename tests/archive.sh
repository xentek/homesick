#!/usr/bin/env bash
set -euo pipefail
tag=$1
dir=$2
os=$(uname -s | tr '[:upper:]' '[:lower:]')
[[ $os != darwin ]] || os=macos
arch=$(uname -m)
[[ $arch != aarch64 ]] || arch=arm64
archive="homesick-$tag-$os-$arch.tar.gz"
if [[ -n ${3:-} && $3 != "$os-$arch" ]]; then
    echo "Runner mismatch: expected $3, got $os-$arch" >&2
    exit 1
fi
(cd "$dir" && shasum -a 256 -c SHA256SUMS)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tar -xzf "$dir/$archive" -C "$tmp" homesick
sh tests/smoke.sh "$tmp/homesick" "$tag"
