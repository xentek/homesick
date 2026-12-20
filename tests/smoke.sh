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
printf 'homesick %s\n' "$version" >"$tmp/expected"
cmp "$tmp/expected" "$tmp/out"

# Exercise the installed binary outside the checkout without HOME or Git.
cp "$binary" "$tmp/homesick"
(
    cd "$tmp"
    unset HOME KCOV_DIR
    binary=./homesick
    check 0 version
    cmp "$tmp/expected" "$tmp/out"
    check 0 help
    for topic in add clone link unlink update pull version help; do
        check 0 help "$topic"
    done
)
for arg in extra --help; do
    check 2 version "$arg"
    printf 'Usage: homesick version\n' | cmp - "$tmp/err"
done
check 0 help
grep -q 'Usage: homesick' "$tmp/out"
check 2
check 2 help unknown
grep -q 'homesick help' "$tmp/err"
check 2 help add extra
grep -q 'Usage: homesick help' "$tmp/err"
check 2 unknown
check 2 link
check 1 pull example
for command in link unlink update; do
    check 1 "$command" example
done
test -z "$(ls -A "$HOME")"

# Missing Git must fail even for a syntactically valid request.
check 1 add example.git example
grep -q 'Git' "$tmp/err"
sh tests/add.sh "$binary" "$tmp"
sh tests/link.sh "$binary" "$tmp"
python3 tests/update.py "$binary"
