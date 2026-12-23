#!/bin/sh
# shellcheck shell=sh disable=SC2016
# Use a recording executable instead of launching a real interactive shell.
set -eu
binary=$1
export HOME="$2/open-home"
mkdir "$HOME"
HOME=$(cd "$HOME" && pwd -P)
export SHELL="$HOME/recording shell"
cat >"$SHELL" <<'SHELL'
#!/bin/sh
set -eu
test "$#" -eq 1 && test "$1" = -i || exit 99
pwd -P >"$HOME/started"
read -r line
printf 'child received %s\n' "$line"
exit "$CHILD_STATUS"
SHELL
chmod +x "$SHELL"

invoke() {
    expected=$1
    shift
    set -- "$binary" "$@"
    if test -n "${KCOV_DIR:-}"; then
        set -- kcov --skip-solibs --include-path="$PWD/src" --exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP "$KCOV_DIR" "$@"
    fi
    status=0
    printf 'input\n' | "$@" >"$HOME/out" 2>"$HOME/err" || status=$?
    if test "$status" -ne "$expected"; then
        cat "$HOME/err" >&2
        echo "Expected $expected, got $status" >&2
        exit 1
    fi
}

export CHILD_STATUS=0
invoke 1 open missing
grep -q 'not found' "$HOME/err"
test ! -e "$HOME/.homezick"
test ! -e "$HOME/.homesick"
invoke 2 cd
invoke 2 open work extra
invoke 2 open --force work
invoke 1 open ../work
test ! -e "$HOME/started"

name='my-work'
legacy="$HOME/.homesick/repos/$name"
current="$HOME/.homezick/repos/$name"
mkdir -p "$legacy"
echo 'echo unexpected >"$HOME/hook"' >"$legacy/.homesickrc"
for command in open cd; do
    invoke 0 -q "$command" "$name" --dry-run
    grep -Fq "$legacy" "$HOME/out"
    test ! -s "$HOME/err"
    test ! -e "$HOME/started"
done
invoke 0 open "$name"
test "$(cat "$HOME/started")" = "$legacy"
test "$(cat "$HOME/out")" = 'child received input'
grep -q 'exit' "$HOME/err"
test ! -e "$HOME/hook"

mkdir -p "$current"
export CHILD_STATUS=37
invoke 37 cd "$name" -q
test "$(cat "$HOME/started")" = "$current"
test "$(cat "$HOME/out")" = 'child received input'
grep -Fq '.homezick/repos' "$HOME/err"
grep -Fq '.homesick/repos' "$HOME/err"
if grep -q 'Type exit' "$HOME/err"; then exit 1; fi

mkdir "$HOME/.homezick/repos/work"
ln -s "$legacy" "$HOME/.homezick/repos/unsafe"
echo untouched >"$HOME/started"
invoke 1 open unsafe
for invalid in '' './shell' "$HOME/absent" "$HOME" "$HOME/started" "$SHELL -i"; do
    SHELL="$invalid" invoke 1 open work
    grep -q SHELL "$HOME/err"
    test ! -s "$HOME/out"
done
unset SHELL
invoke 1 cd work
grep -q SHELL "$HOME/err"
test "$(cat "$HOME/started")" = untouched
