#!/bin/sh
# shellcheck shell=sh disable=SC2016
# Called by smoke.sh with its isolated temporary directory and HOME.
set -eu
case "$1" in
    /*) binary=$1 ;;
    *) binary="$PWD/$1" ;;
esac
tmp=$2
src=$PWD/src
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
export GIT_ALLOW_PROTOCOL=file
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
cd "$tmp"
git init -q seed
mkdir seed/home
echo dotfile >seed/home/.example
echo 'touch "$HOME/rc-ran"' >seed/.homesickrc
git -C seed add .
git -C seed -c user.email=test@example.org -c user.name=Test -c commit.gpgsign=false commit -qm init
git clone -q --bare seed 'my-dots.git'

run() {
    set -- "$binary" "$@"
    if test -n "${KCOV_DIR:-}"; then
        set -- kcov --skip-solibs --include-path="$src" --exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP "$KCOV_DIR" "$@"
    fi
    "$@"
}

reject() {
    if run "$@" >out 2>err; then
        echo "Unexpected success for $1" >&2
        exit 1
    fi
    test -s err
}

for command in add clone; do
    export HOME="$tmp/$command-home"
    mkdir "$HOME"
    repos=$HOME/.homezick/repos
    reject "$command" --help
    for name in '' .. .git ../exit /absolute 'nested/path' '-bad'; do
        reject "$command" 'my-dots.git' "$name"
    done
    test ! -e "$HOME/.homezick"
    test ! -e "$HOME/.homesick"
    (cd seed && run "$command" .)
    cmp seed/home/.example "$repos/seed/home/.example"
    test ! -e "$repos/.git"
    run "$command" 'my-dots.git/'
    cmp seed/home/.example "$repos/my-dots/home/.example"
    cmp seed/.homesickrc "$repos/my-dots/.homesickrc"
    test ! -e "$HOME/.example"
    test ! -e "$HOME/rc-ran"
    # Castle name with semicolons is rejected by validName (see #89).
    # Keep .homesickrc test with a valid name to verify hooks are never executed.
    name='my-castle'
    run "$command" "$tmp/my-dots.git" "$name"
    git -C "$repos/$name" rev-parse --verify HEAD >/dev/null
    echo keep >"$repos/my-dots/home/.example"
    reject "$command" 'my-dots.git'
    grep -q keep "$repos/my-dots/home/.example"
    reject "$command" './missing.git' broken
    run "$command" "file://$tmp/seed" from-url --quiet >out 2>err
    test ! -s out
    test ! -s err
    cmp seed/home/.example "$repos/from-url/home/.example"
    test ! -e "$repos/broken"
    legacy=$HOME/.homesick/repos
    mkdir -p "$legacy/old" "$legacy/seed"
    reject "$command" seed old
    test ! -e "$repos/old"
    reject "$command" seed seed
    grep -Fq "$HOME/.homezick/repos/seed" err
    grep -Fq "$HOME/.homesick/repos/seed" err
    mkdir "$legacy/legacy"
    git clone -q --bare seed "$HOME/legacy.git"
    reject "$command" "$HOME/legacy.git"
    test ! -e "$repos/legacy"
    mkdir "$repos/empty"
    reject "$command" 'my-dots.git' empty
    test -z "$(ls -A "$repos/empty")"
    mkdir "$HOME/outside"
    ln -s "$HOME/outside" "$repos/other"
    reject "$command" 'my-dots.git' other
    test -L "$repos/other"
    test -z "$(ls -A "$HOME/outside")"
    test -z "$(find "$repos" -name '.clone-*' -print)"
done

export HOME="$tmp/unsafe-home"
mkdir "$HOME" "$HOME/outside"
ln -s "$HOME/outside" "$HOME/.homesick"
reject add 'my-dots.git'
test -z "$(ls -A "$HOME/outside")"
export HOME="$tmp/unsafe-repos"
mkdir -p "$HOME/.homesick" "$HOME/outside"
ln -s "$HOME/outside" "$HOME/.homesick/repos"
reject add 'my-dots.git'
test -z "$(ls -A "$HOME/outside")"
HOME=relative reject add 'my-dots.git'
unset HOME
reject add 'my-dots.git'
