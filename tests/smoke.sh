#!/bin/sh
# shellcheck shell=sh disable=SC2030,SC2031,SC2012,SC2016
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
printf 'homezick %s\n' "$version" >"$tmp/expected"
cmp "$tmp/expected" "$tmp/out"

# Exercise the installed binary outside the checkout without HOME or Git.
cp "$binary" "$tmp/homezick"
(
    cd "$tmp"
    unset HOME KCOV_DIR
    binary=./homezick
    check 0 version
    cmp "$tmp/expected" "$tmp/out"
    check 0 help
    for topic in doctor exec exec_all rc add clone new generate list show_path open cd link unlink remove destroy rm update pull migrate version help; do
        check 0 help "$topic"
    done
)
for arg in extra --help; do
    check 2 version "$arg"
    printf 'Usage: homezick version\n' | cmp - "$tmp/err"
done
check 0 help
grep -q 'Usage: homezick' "$tmp/out"
check 2
check 2 help unknown
grep -q 'homezick help' "$tmp/err"
check 2 help add extra
grep -q 'Usage: homezick help' "$tmp/err"
check 2 unknown
grep -q 'Unknown command' "$tmp/err"

# No Git on PATH and no castle. Ruby-style flags must never be interpreted.
for name in push commit track diff status; do
    check 0 help "$name"
    cp "$tmp/out" "$tmp/guidance"
    grep -Fq 'homezick open <castle>' "$tmp/guidance"
    check 2 "$name"
    cmp "$tmp/guidance" "$tmp/err"
    case "$name" in
        push) check 2 push missing --force ;;
        commit) check 2 commit missing -m "message with spaces" ;;
        track) check 2 track "$HOME/.vimrc" missing ;;
        diff) check 2 diff missing --cached ;;
        status) check 2 -q status missing ;;
    esac
    cmp "$tmp/guidance" "$tmp/err"
done

# Give the CLI a real castle directory and observable Git and shell stand-ins.
(
    export HOME="$tmp/probe"
    mkdir -p "$HOME/.homezick/repos/work/home" "$tmp/bin"
    printf 'original\n' >"$HOME/.vimrc"
    printf '%s\n' '#!/bin/sh' 'echo invoked >"$HOME/invoked"' >"$tmp/bin/git"
    chmod +x "$tmp/bin/git"
    export SHELL="$tmp/bin/git"
    for name in push commit track diff status; do
        status=0
        PATH="$tmp/bin" "$binary" "$name" work "$HOME/.vimrc" >"$tmp/out" 2>"$tmp/err" || status=$?
        test "$status" -eq 2
        test ! -s "$tmp/out"
        grep -Fq 'intentionally unsupported' "$tmp/err"
    done
    test ! -e "$HOME/invoked"
    test ! -L "$HOME/.vimrc"
    printf 'original\n' | cmp - "$HOME/.vimrc"
    test -z "$(ls -A "$HOME/.homezick/repos/work/home")"
)
check 2 link
check 1 pull example
for command in link unlink update; do
    check 1 "$command" example
done
test -z "$(ls -A "$HOME")"

# Flag handling is independent of Git and the caller's environment.
for flag in -v --version; do
    (unset HOME; PATH=/nonexistent "$binary" "$flag") >"$tmp/out" 2>"$tmp/err"
    cmp "$tmp/expected" "$tmp/out"
    grep -q 'deprecated.*homezick version' "$tmp/err"
done
check 0 -q version
cmp "$tmp/expected" "$tmp/out"
check 0 help clone --quiet
grep -q 'dry-run' "$tmp/out"
for flag in --no-pretend --skip-pretend --skip-skip --skip-quiet; do
    check 2 add example.git "$flag"
    grep -Fq -- "$flag was deprecated and removed" "$tmp/err"
done
for flag in -p --pretend; do
    check 2 "$flag" link work
    grep -q -- '-d or --dry-run' "$tmp/err"
done
check 2 link work --force -s
check 2 unlink --skip work
check 2 -d version
check 2 -d help
check 2 clone repo --force
check 2 pull work --no-skip
check 2 link work --unknown
for command in add clone; do
    check 0 -q "$command" repo example -d
    grep -Fq "$HOME/.homezick/repos/example" "$tmp/out"
    check 0 "$command" --dry-run repo
    grep -q 'offline' "$tmp/out"
done
test -z "$(ls -A "$HOME")"

# Missing Git must fail even for a syntactically valid request.
check 1 add example.git example
grep -q 'Git' "$tmp/err"
sh tests/add.sh "$binary" "$tmp"
sh tests/link.sh "$binary" "$tmp"
sh tests/open.sh "$binary" "$tmp"
python3 tests/new.py "$binary"
python3 tests/list.py "$binary"
python3 tests/update.py "$binary"
python3 tests/remove.py "$binary"
python3 tests/migrate.py "$binary"
python3 tests/disabled.py "$binary"

python3 tests/doctor.py "$binary"
