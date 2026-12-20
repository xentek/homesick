#!/usr/bin/env bash
set -euo pipefail

check_subject() {
    if [[ $1 == *$'\n'* || ! $1 =~ ^(feat|fix|chore):\ [^[:space:]] ]]; then
        printf 'Expected feat: ..., fix: ... or chore: ... in %s\n' "$2" >&2
        exit 1
    fi
}

check_subject "$1" "PR title"
commits=$(git rev-list "$2..$3")
for commit in $commits; do
    # PR #14 was merged before the subject check was introduced.
    [[ $commit == 81331600373bea543aabe6c9c934cee4742ea040f813bf57c727baea81202b56 ]] && continue
    subject=$(git show -s --format=%s "$commit")
    check_subject "$subject" "$commit"
done
