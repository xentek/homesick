#!/usr/bin/env bash
# CI uses strict four-target packaging. Local callers may request native
# packaging or an explicit fallback after a failed cross-target build.
set -euo pipefail
tag=${1:?expected a version tag}
out=${2:?expected a new output directory}
mode=${3:-all}
case "$out" in
    /*) ;;
    *) out="$PWD/$out" ;;
esac

case "$mode" in
    all|auto|native|linux-x86_64|linux-arm64|macos-x86_64|macos-arm64) ;;
    *) echo "Invalid package target: $mode" >&2; exit 2 ;;
esac
if [[ -e "$out" || -L "$out" ]]; then
    echo "Package destination already exists: $out. Choose a fresh directory." >&2
    exit 1
fi

mkdir -p "$(dirname "$out")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/all" "$work/native"

native_target() {
    case $(uname -s) in
        Linux) os=linux ;;
        Darwin) os=macos ;;
        *) echo 'Unsupported native OS.' >&2; return 1 ;;
    esac
    case $(uname -m) in
        x86_64) arch=x86_64 ;;
        aarch64|arm64) arch=arm64 ;;
        *) echo 'Unsupported native architecture.' >&2; return 1 ;;
    esac
    printf '%s-%s\n' "$os" "$arch"
}

build_archives() {
    local stage=$1 target os arch prefix
    shift
    for target in "$@"; do
        os=${target%-*}
        arch=${target#*-}
        prefix="$stage-build-$target"
        # Each target has a distinct install prefix, so an earlier target
        # cannot accidentally supply the binary for a later target.
        zig build --prefix "$prefix" -Doptimize=ReleaseFast -Dtarget="${arch/arm64/aarch64}-$os" -Dtag="$tag" || return
        tar -czf "$stage/homezick-$tag-$target.tar.gz" -C "$prefix/bin" homezick || return
    done
}

all_targets=(linux-x86_64 linux-arm64 macos-x86_64 macos-arm64)
stage="$work/all"
case "$mode" in
    all) build_archives "$stage" "${all_targets[@]}" ;;
    auto)
        if ! build_archives "$stage" "${all_targets[@]}"; then
            echo 'Cross-target packaging failed; attempting native-only packaging. Inspect the build error above.' >&2
            stage="$work/native"
            target=$(native_target)
            # A fallback must use the native build's current output, never
            # an archive left by the failed four-target attempt.
            build_archives "$stage" "$target"
            echo "Native-only package created for $target."
        else
            echo 'Packages created for all four targets.'
        fi
        ;;
    native)
        target=$(native_target)
        build_archives "$stage" "$target"
        echo "Native-only package created for $target."
        ;;
    *) build_archives "$stage" "$mode" ;;
esac

(
    cd "$stage"
    if command -v sha256sum >/dev/null; then
        sha256sum -- *.tar.gz > SHA256SUMS
        sha256sum --check SHA256SUMS
    else
        shasum -a 256 -- *.tar.gz > SHA256SUMS
        shasum -a 256 -c SHA256SUMS
    fi
)
# Only expose the destination once every requested archive and its checksum
# have passed. Refuse any existing directory, including a concurrent creator.
mkdir "$out"
mv "$stage"/* "$out/"
