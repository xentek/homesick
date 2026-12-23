#!/bin/sh
# shellcheck shell=sh disable=SC2016,SC2012
# All source and destination fixtures live under smoke.sh's temporary home.
set -eu
binary=$1
export HOME="$2/link-home"
repos=$HOME/.homesick/repos
castle=$repos/work
src=$castle/home
mkdir -p "$src/.config/app settings" "$src/bin" "$src/empty" "$HOME/.config"
echo keep >"$HOME/.config/local"
echo profile >"$src/.profile"
echo ordinary >"$src/plain"
echo 'touch "$HOME/ran-rc"' >"$castle/.homesickrc"
printf '.config\n.config\n' >"$castle/.homesick_subdir"
echo ignored >"$castle/README.md"

invoke() {
    set -- "$binary" "$@"
    if test -n "${KCOV_DIR:-}"; then
        set -- "$(command -v kcov)" --include-path="$PWD/src" --exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP "$KCOV_DIR" "$@"
    fi
    PATH=/nonexistent "$@" >"$HOME/out" 2>"$HOME/err"
}

run() {
    invoke link "$@"
}

reject() {
    if run "$@"; then
        echo "Expected link failure" >&2
        exit 1
    fi
    test -s "$HOME/err"
}

run work </dev/null || { cat "$HOME/err"; exit 1; }
test -L "$HOME/.profile"
test -L "$HOME/plain"
test -L "$HOME/bin"
test -L "$HOME/empty"
test ! -L "$HOME/.config"
test -L "$HOME/.config/app settings"
test ! -e "$HOME/README.md"
test ! -e "$HOME/ran-rc"
grep -q keep "$HOME/.config/local"
cmp "$src/.profile" "$HOME/.profile"
ln -s ../.homesick/repos/work/home/.config/relative "$HOME/.config/relative"
echo relative >"$src/.config/relative"
run work </dev/null
test "$(readlink "$HOME/.config/relative")" = ../.homesick/repos/work/home/.config/relative
if grep -q 'Replace?' "$HOME/err"; then exit 1; fi

# Round trip, including a relative symlink and an absolute Ruby-style link.
ln -s "$src/ruby" "$HOME/ruby"
echo ruby >"$src/ruby"
invoke unlink work </dev/null
grep -q 'Unlinked ~/.profile' "$HOME/err"
for path in .profile plain bin empty ruby '.config/app settings' .config/relative; do
    test ! -L "$HOME/$path"
    test ! -e "$HOME/$path"
done
test -d "$HOME/.config"
grep -q keep "$HOME/.config/local"
grep -q profile "$src/.profile"
test -d "$src/bin"
invoke unlink work </dev/null
grep -q 'Skipped ~/.profile (missing)' "$HOME/err"
run work </dev/null

# Explicit consent replaces only the conflicting entries, in sorted order.
mkdir -p "$repos/other/home" "$HOME/tree/child" "$src/tree"
echo foreign >"$repos/other/home/foreign"
ln -s "$repos/other/home/foreign" "$HOME/foreign"
ln -s missing "$HOME/broken"
ln -s "$repos/other/home" "$HOME/tree/child/outside"
echo old >"$HOME/tree/child/file"
echo old >"$HOME/file"
for name in broken file foreign; do echo new >"$src/$name"; done
printf 'n\n\nno\nn\n' | run work
test "$(readlink "$HOME/broken")" = missing
grep -q old "$HOME/file"
grep -q foreign "$HOME/foreign"
grep -q old "$HOME/tree/child/file"
grep -q 'directory and all its contents' "$HOME/err"
grep -q 'Skipped ~/tree' "$HOME/err"
reject work </dev/null
printf 'q\n' | reject work
test "$(readlink "$HOME/broken")" = missing
printf 'yes\nY\ny\ny\n' | run work
for name in broken file foreign tree; do test -L "$HOME/$name"; done
grep -q foreign "$repos/other/home/foreign"
grep -q new "$HOME/foreign"
grep -q new "$src/file"
run work </dev/null

# Invalid layouts must fail before even the first valid link is created.
bad=$repos/bad
mkdir -p "$bad/home/shared/deep" "$HOME/outside"
echo pending >"$bad/home/aaa"
echo nested >"$bad/home/shared/deep/item"
for path in '../outside' /absolute missing 'shared/../deep' '.homesick/repos' '.homezick/repos'; do
    echo "$path" >"$bad/.homesick_subdir"
    reject bad </dev/null
    test ! -L "$HOME/aaa"
done
ln -s "$HOME/outside" "$bad/home/escape"
echo escape >"$bad/.homesick_subdir"
reject bad </dev/null
echo shared/deep >"$bad/.homesick_subdir"
ln -s "$HOME/outside" "$HOME/shared"
reject bad </dev/null
test ! -L "$HOME/aaa"
test -z "$(ls -A "$HOME/outside")"
unlink "$HOME/shared"
unlink "$bad/home/escape"
run bad </dev/null
test -L "$HOME/shared/deep/item"
test ! -L "$HOME/shared/deep"
test ! -L "$HOME/shared"

mkdir "$repos/invalid"
reject invalid </dev/null
ln -s "$src" "$repos/invalid/home"
reject invalid </dev/null
reject ../work </dev/null
mkdir -p "$repos/meta/home"
ln -s "$castle/.homesick_subdir" "$repos/meta/.homesick_subdir"
reject meta </dev/null
mkdir "$repos/empty" "$repos/empty/home"
run empty </dev/null
mkdir -p "$repos/protected/home/.homesick"
reject protected </dev/null
test -d "$repos/work/home"

# A castle only owns links to its current entries. Preserve user replacements,
# other castles, stale paths and links whose targets cannot be verified.
unlink "$HOME/foreign"
ln -s "$repos/other/home/foreign" "$HOME/foreign"
unlink "$HOME/file"
echo personal >"$HOME/file"
unlink "$HOME/tree"
mkdir "$HOME/tree"
echo kept >"$HOME/tree/local"
unlink "$HOME/broken"
ln -s nowhere/broken "$HOME/broken"
mv "$src/plain" "$src/renamed"
ln -s absent "$src/dangling"
ln -s "$src/dangling" "$HOME/dangling"
ln -s "$src/file" "$HOME/unrelated"
invoke unlink work </dev/null
grep -q 'Skipped ~/foreign' "$HOME/err"
grep -q 'Skipped ~/broken' "$HOME/err"
grep -q 'Skipped ~/file' "$HOME/err"
test ! -L "$HOME/dangling"
test -L "$src/dangling"
test -L "$HOME/plain"
test -L "$HOME/unrelated"
test "$(readlink "$HOME/broken")" = nowhere/broken
test "$(readlink "$HOME/foreign")" = "$repos/other/home/foreign"
grep -q personal "$HOME/file"
grep -q kept "$HOME/tree/local"
grep -q new "$src/file"
grep -q new "$src/foreign"
grep -q foreign "$repos/other/home/foreign"
test ! -e "$HOME/ran-rc"
invoke unlink other </dev/null
test ! -L "$HOME/foreign"
grep -q foreign "$repos/other/home/foreign"

# Validate all parents first. Never follow or recreate a shared parent.
mv "$HOME/shared" "$HOME/moved"
ln -s "$HOME/moved" "$HOME/shared"
if invoke unlink bad </dev/null; then exit 1; fi
test -L "$HOME/aaa"
test -L "$HOME/moved/deep/item"
unlink "$HOME/shared"
invoke unlink bad </dev/null
test ! -L "$HOME/aaa"
test ! -e "$HOME/shared"
test -L "$HOME/moved/deep/item"
test -z "$(find "$HOME" -name '.homesick-replace-*' -print)"

# Either manifest works in either store, including nested shared directories.
for store in .homezick .homesick; do
    for marker in .homezick_subdir .homesick_subdir; do
        export HOME="$2/$store-$marker"
        repo=$HOME/$store/repos/work
        mkdir -p "$repo/home/.config/app"
        echo data >"$repo/home/.config/app/file"
        echo .config/app >"$repo/$marker"
        run work
        test ! -L "$HOME/.config"
        test ! -L "$HOME/.config/app"
        # Temporary directories can have a different physical path on macOS.
        test -L "$HOME/.config/app/file"
        test "$HOME/.config/app/file" -ef "$repo/home/.config/app/file"
        invoke unlink work
        test ! -L "$HOME/.config/app/file"
        test "$(cat "$repo/$marker")" = .config/app
        test "$(ls -A "$repo" | wc -l)" -eq 2
    done
done

cp "$repo/.homesick_subdir" "$repo/.homezick_subdir"
run work
: >"$repo/.homesick_subdir"
if invoke unlink work; then exit 1; fi
grep -q 'differ' "$HOME/err"
test -L "$HOME/.config/app/file"
touch "$repo/home/another"
reject work
test ! -L "$HOME/another"
cp "$repo/.homezick_subdir" "$repo/.homesick_subdir"
mkdir -p "$HOME/.homezick/repos/work/home"
for command in link unlink; do
    if invoke "$command" work; then exit 1; fi
    grep -Fq "$HOME/.homezick/repos/work" "$HOME/err"
    grep -Fq "$HOME/.homesick/repos/work" "$HOME/err"
done
test -L "$HOME/.config/app/file"
test ! -L "$HOME/another"

for component in .homezick .homezick/repos .homezick/repos/work; do
    HOME=$(mktemp -d "$2/unsafe.XXXXXX")
    mkdir -p "$HOME/.homesick/repos/work/home" "$HOME/$(dirname "$component")"
    touch "$HOME/.homesick/repos/work/home/file"
    ln -s "$HOME/missing" "$HOME/$component"
    reject work
    test ! -L "$HOME/file"
done

export HOME="$2/options-home"
repo=$HOME/.homezick/repos/work
mkdir -p "$repo/home/.config/app"
echo .config >"$repo/.homezick_subdir"
echo castle >"$repo/home/file"
echo local >"$HOME/file"
invoke -q link work --dry-run --force </dev/null
grep -q 'Would replace ~/file' "$HOME/out"
grep -q 'Would create parents' "$HOME/out"
test ! -e "$HOME/.config"
test "$(cat "$HOME/file")" = local
if invoke link -s -f work; then exit 1; else test "$?" = 2; fi
test ! -e "$HOME/.config"
invoke link --skip work -q </dev/null
test ! -s "$HOME/err"
test -L "$HOME/.config/app"
test "$(cat "$HOME/file")" = local
printf 'n\n' | invoke link -s work --no-skip --quiet
grep -q 'Replace?' "$HOME/err"
test "$(cat "$HOME/file")" = local
invoke link work -f -q </dev/null
test -L "$HOME/file"
test ! -s "$HOME/err"
invoke unlink work -d -q
grep -q 'Would unlink ~/file' "$HOME/out"
test -L "$HOME/file"
test -L "$HOME/.config/app"
invoke --quiet unlink work
test ! -s "$HOME/err"
test ! -L "$HOME/file"
mkdir "$HOME/file"
echo keep >"$HOME/file/child"
invoke link --skip -d work
grep -q 'Would skip ~/file' "$HOME/out"
test -f "$HOME/file/child"
invoke link -q --force work
grep -q 'all its contents' "$HOME/err"
test -L "$HOME/file"
invoke unlink -q work
rmdir "$HOME/.config"
ln -s "$repo/home" "$HOME/.config"
if invoke link --force work; then exit 1; fi
test ! -L "$HOME/file"
test ! -e "$repo/home/app"
mkdir -p "$HOME/.homesick/repos/work"
if invoke link --force work; then exit 1; fi
grep -q 'duplicate' "$HOME/err"
test ! -L "$HOME/file"
