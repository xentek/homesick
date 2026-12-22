#!/usr/bin/env bash
set -euo pipefail

check_subject() {
    if [[ $1 == *$'\n'* || ! $1 =~ ^(feat|fix|chore|docs|ci|perf|test)(\(.*\))?!?\:\ [^[:space:]] ]]; then
        printf 'Expected one of: feat, fix, chore, docs, ci, perf, test in %s\n' "$2" >&2
        exit 1
    fi
}

is_merge() {
    [[ $1 == Merge\ pull\ request\ * || $1 == Merge\ branch\ * || $1 == Merge\ remote\ tracking\ * ]]
}

if is_merge "$1"; then
    commits=$(git rev-list "$2..$3")
    for commit in $commits; do
        subject=$(git show -s --format=%s "$commit")
        if is_merge "$subject"; then
            continue
        fi
        check_subject "$subject" "$commit"
    done
    exit 0
fi

check_subject "$1" "PR title"
commits=$(git rev-list "$2..$3")
for commit in $commits; do
    subject=$(git show -s --format=%s "$commit")
    if is_merge "$subject"; then
        continue
    fi
    check_subject "$subject" "$commit"
done
