#!/bin/sh
set -eu
binary=$1
version=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir "$HOME"

check() {
    expected=$1
    shift
    status=0
    set -- "$binary" "$@"
    if test -n "${KCOV_DIR:-}"; then
        set -- "$(command -v kcov)" --include-path="$PWD/src" --exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP "$KCOV_DIR" "$@"
    fi
    PATH=/nonexistent "$@" >"$tmp/out" 2>"$tmp/err" || status=$?
    test "$status" -eq "$expected"
    if test "$expected" -eq 0; then
        test ! -s "$tmp/err"
        test -s "$tmp/out"
    else
        test ! -s "$tmp/out"
        test -s "$tmp/err"
    fi
}

check 0 version
printf 'homesick %s\n' "$version" | cmp - "$tmp/out"
check 0 help
grep -q 'Usage: homesick' "$tmp/out"
check 2
check 2 unknown
check 2 link
check 1 clone example.git example
for command in link unlink update; do
    check 1 "$command" example
done
test -z "$(ls -A "$HOME")"
