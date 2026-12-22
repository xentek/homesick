"""Validate release history and select GitHub release flags."""
import os
import re
import subprocess
import sys

NUMBER = r"(?:0|[1-9][0-9]*)"
IDENT = rf"(?:{NUMBER}|[0-9]*[A-Za-z-][0-9A-Za-z-]*)"
VERSION = re.compile(
    rf"v{NUMBER}\.{NUMBER}\.{NUMBER}"
    rf"(?P<pre>-{IDENT}(?:\.{IDENT})*)?"
    r"(?P<build>\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?"
)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def check_history(revision, tag=None):
    # The repository's initial README/license commit predates releases.
    history = git("rev-list", "--first-parent", "--reverse", "origin/main").splitlines()[1:]
    if revision not in history:
        sys.exit("Release commit must be on the first-parent history of main")
    tags = {}
    refs = git("for-each-ref", "--format=%(refname:strip=2) %(*objectname)", "refs/tags")
    for ref in refs.splitlines():
        name, *target = ref.split()
        if target and VERSION.fullmatch(name):
            tags.setdefault(target[0], []).append(name)

    for index, commit in enumerate(history):
        names = tags.get(commit, [])
        if commit == revision:
            if tag is not None and names != [tag]:
                # Reject commits with duplicate tags.
                if len(names) > 1:
                    sys.exit(f"Expected exactly one tag on {revision[:8]}, found {names}")
                # Tag is on a different commit — validate it exists and points
                # to a non-exempt commit.
                try:
                    git("rev-parse", f"refs/tags/{tag}", "--quiet")
                except subprocess.CalledProcessError:
                    sys.exit(f"Tag {tag!r} not found in refs/tags")
                try:
                    tag_commit = git("rev-parse", f"{tag}^{{commit}}")
                except subprocess.CalledProcessError:
                    tag_commit = ""
                if not tag_commit:
                    # Tag exists but we can't resolve it — unlikely, reject.
                    sys.exit(f"{tag} must be an annotated tag")
                if tag_commit in history:
                    # Tag is on a commit in our history; verify it's
                    # on a non-exempt commit.
                    tag_msg = git("log", "-1", "--format=%s", tag_commit).strip()
                    tag_parents = git("rev-parse", f"{tag_commit}^@").splitlines()
                    tag_is_merge = len(tag_parents) > 1
                    tag_is_pr = bool(re.search(r"\s\(#\d+\)\s*$", tag_msg))
                    if tag_is_merge or tag_is_pr:
                        sys.exit(f"{tag} must be on a feature/fix commit, not a merge")
                    if not tag_msg.startswith("feat:") and not tag_msg.startswith("fix:"):
                        sys.exit(f"{tag} must be on a feature/fix commit")
                else:
                    # Tag points to a commit outside first-parent history
                    # (e.g., excluded initial commit or side branch) — reject.
                    sys.exit(f"{tag} must be on a commit in main history")
            if not names and tag is None:
                print(f"::notice::After CI passes, push an annotated version tag for {commit}")
            break
        # Non-release commits (chore, docs, PR merge commits, multi-parent merges)
        # are exempt from the tag requirement.
        msg = git("log", "-1", "--format=%s", commit).strip()
        parents = git("rev-parse", f"{commit}^@").splitlines()
        is_merge = len(parents) > 1
        is_pr_merge = bool(re.search(r"\s\(#\d+\)\s*$", msg))
        if is_merge or is_pr_merge or not (msg.startswith("feat:") or msg.startswith("fix:")):
            continue
        if len(names) != 1:
            sys.exit(f"Expected one annotated SemVer tag on {commit}, found {names}")
        if index == 0 and names != ["v0.0.0"]:
            sys.exit("The first release must be v0.0.0")


def settings(tag):
    match = VERSION.fullmatch(tag)
    if not match:
        sys.exit(f"Invalid release tag: {tag!r}")
    return {
        "tag": tag,
        "latest": str(not (match["pre"] or match["build"])).lower(),
        "prerelease": str(bool(match["pre"])).lower(),
    }


if __name__ == "__main__":
    tag = None
    if os.environ["GITHUB_EVENT_NAME"] == "push":
        if os.environ["GITHUB_REF_TYPE"] == "tag":
            tag = os.environ["GITHUB_REF_NAME"]
            # Resolve the commit the tag points to (HEAD may be ahead if fix
            # commits were added after the feature merge).
            revision = git("rev-parse", f"refs/tags/{tag}^{{commit}}")
        else:
            revision = git("rev-parse", "HEAD")
            # When CI triggers as a branch push, check if HEAD or any
            # ancestor has an annotated tag. Use the latest one.
            if not tag:
                try:
                    for ref in git("tag", "--merged", "HEAD", "--format=%(refname:strip=2)").splitlines():
                        if VERSION.fullmatch(ref):
                            tag = ref
                except subprocess.CalledProcessError:
                    pass
        check_history(revision, tag)
    elif os.environ["GITHUB_EVENT_NAME"] == "pull_request":
        # Exercise both suffixes in the native archive tests on every PR.
        tag = "v0.0.0-rc.1+build.2"
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        for key, value in settings(tag or "v0.0.0").items():
            print(f"{key}={value}", file=output)
