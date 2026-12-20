"""Run the installed CLI against local-only Git remotes."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class UpdateTests(unittest.TestCase):
    def git(self, repo, *args):
        return subprocess.check_output(
            ["git", "-C", repo, *args], env=self.env, stderr=subprocess.PIPE
        ).strip()

    def commit(self, repo, name, contents):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents)
        self.git(repo, "add", "-f", "--", name)
        self.git(repo, "commit", "-qm", "change " + name)

    def push(self, name="home/new", contents="remote"):
        self.commit(self.peer, name, contents)
        self.git(self.peer, "push", "-q", "origin", "main")

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve()
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / ".config"),
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_TERMINAL_PROMPT="0", GIT_ALLOW_PROTOCOL="file")
        self.peer = self.home / "peer"
        self.remote = self.home / "origin.git"
        self.castle = self.home / ".homesick/repos/work"
        self.git(self.home, "init", "-q", "-b", "main", self.peer)
        self.identity(self.peer)
        self.commit(self.peer, "home/file", "initial")
        self.commit(self.peer, ".gitignore", "ignored\n")
        self.git(self.home, "clone", "--bare", self.peer, self.remote)
        self.git(self.peer, "remote", "add", "origin", self.remote)
        self.git(self.home, "clone", self.remote, self.castle)
        self.identity(self.castle)
        (self.home / "file").symlink_to(self.castle / "home/file")

    def identity(self, repo):
        self.git(repo, "config", "user.name", "Tester")
        self.git(repo, "config", "user.email", "tester@example.org")

    def snapshot(self):
        c = self.castle
        files = {}
        for path in c.rglob("*"):
            relative = path.relative_to(c)
            if ".git" in relative.parts:
                continue
            files[relative] = (os.readlink(path) if path.is_symlink() else
                               path.read_bytes() if path.is_file() else None)
        return (self.git(c, "rev-parse", "HEAD"), self.git(c, "branch", "--show-current"),
                self.git(c, "ls-files", "--stage", "-z"), self.git(c, "stash", "list"),
                files, os.readlink(self.home / "file"), os.listdir(self.castle.parent))

    def invoke(self, command="update", name="work", *flags):
        args = [BINARY, command, name, *flags]
        if "KCOV_DIR" in self.env:
            args = ["kcov", "--skip-solibs", f"--include-path={SRC}",
                    "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", self.env["KCOV_DIR"], *args]
        return subprocess.run(args, cwd=self.home, env=self.env, capture_output=True, text=True)

    def refuse(self, reason, both=False):
        before = self.snapshot()
        for command in (("update", "pull") if both else ("update",)):
            result = self.invoke(command)
            self.assertEqual(result.returncode, 1, result)
            self.assertIn("work", result.stderr)
            self.assertIn(reason, result.stderr)
            self.assertIn("git status", result.stderr)
            self.assertEqual(self.snapshot(), before)
            self.assertFalse((self.home / "new").is_symlink())

    def test_duplicate_blocks_both_commands(self):
        self.push()
        other = self.home / ".homezick/repos/work"
        other.mkdir(parents=True)
        self.refuse("duplicate", both=True)
        self.assertEqual(list(other.iterdir()), [])

    def test_new_store_fast_forward_and_dirty_refusal(self):
        target = self.home / ".homezick/repos/work"
        target.parent.mkdir(parents=True)
        self.castle = self.castle.rename(target)
        link = self.home / "file"
        link.unlink()
        link.symlink_to(target / "home/file")
        self.push("home/file", "updated")
        result = self.invoke("pull")
        self.assertEqual(result.returncode, 0, result)
        self.assertEqual(link.read_text(), "updated")
        link.write_text("local")
        self.refuse("changes", both=True)

    def test_preview_leaves_refs_index_objects_and_worktree_unchanged(self):
        self.push()
        def snapshot():
            return {p.relative_to(self.castle): p.read_bytes() for p in self.castle.rglob("*") if p.is_file()}

        before = snapshot()
        for command in ("update", "pull"):
            result = self.invoke(command, "work", "--dry-run", "-q")
            self.assertEqual(result.returncode, 0, result)
            self.assertIn("offline", result.stdout)
            self.assertEqual(result.stderr, "")
            self.assertEqual(snapshot(), before)
        result = self.invoke("pull", "work", "--quiet")
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))
        self.assertTrue((self.castle / "home/new").exists())
        (self.castle / "home/file").write_text("changed")
        before = snapshot()
        for flag, status in (("-d", 1), ("--force", 2)):
            result = self.invoke("update", "work", "-q", flag)
            self.assertEqual(result.returncode, status, result)
            self.assertTrue(result.stderr)
            self.assertEqual(snapshot(), before)

    def test_equal_and_fast_forward(self):
        before = self.snapshot()
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result)
        self.assertIn("up to date", result.stdout)
        self.assertEqual(self.snapshot(), before)
        self.git(self.castle, "branch", "-m", "local-name")
        for command in ("update", "pull"):
            self.push("home/file", command)
            self.push("home/new", command)
            result = self.invoke(command)
            self.assertEqual(result.returncode, 0, result)
            self.assertIn("Fast-forwarded", result.stdout)
            self.assertEqual(self.git(self.castle, "rev-parse", "HEAD"),
                             self.git(self.peer, "rev-parse", "HEAD"))
            self.assertEqual((self.home / "file").read_text(), command)
            self.assertFalse((self.home / "new").is_symlink())
            self.assertEqual(self.git(self.castle, "status", "--porcelain"), b"")

    def test_only_tracked_branch_is_fetched(self):
        c = self.castle
        old = self.git(c, "rev-parse", "origin/main")
        self.git(self.peer, "checkout", "-qb", "team/dots")
        self.commit(self.peer, "home/file", "topic")
        self.git(self.peer, "push", "origin", "team/dots")
        self.git(self.peer, "checkout", "-q", "main")
        self.push("home/file", "default")
        self.git(c, "config", "branch.main.merge", "refs/heads/team/dots")
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result)
        self.assertEqual((c / "home/file").read_text(), "topic")
        self.assertEqual(self.git(c, "rev-parse", "origin/main"), old)
        self.assertEqual(self.git(c, "rev-parse", "HEAD"),
                         self.git(self.peer, "rev-parse", "team/dots"))

    def test_dirty_before_fetch(self):
        self.push()
        c = self.castle
        old = self.git(c, "rev-parse", "origin/main")
        (c / "untracked").write_text("keep")
        self.git(c, "config", "status.showUntrackedFiles", "no")
        self.refuse("untracked", both=True)
        (c / "untracked").unlink()
        (c / "home/file").write_text("local")
        self.refuse("uncommitted")
        self.git(c, "add", "home/file")
        self.refuse("uncommitted")
        self.assertEqual(self.git(c, "rev-parse", "origin/main"), old)

    def test_ahead_and_mergeable_divergence(self):
        self.commit(self.castle, "local", "mine")
        self.refuse("ahead", both=True)
        self.push()
        self.refuse("diverged", both=True)

    def test_conflict_and_interrupted_merge(self):
        self.commit(self.castle, "home/file", "mine")
        self.push("home/file", "theirs")
        self.refuse("diverged")
        with self.assertRaises(subprocess.CalledProcessError):
            self.git(self.castle, "merge", "origin/main")
        self.assertTrue(self.git(self.castle, "ls-files", "-u"))
        self.refuse("in progress")

    def test_rewritten_origin(self):
        self.git(self.remote, "update-ref", "refs/heads/main", "HEAD~1")
        self.refuse("rewritten")

    def test_ignored_collision(self):
        (self.castle / "ignored").write_text("private")
        self.push("ignored")
        self.refuse("overwrite")

    def test_ignored_file_blocks_directory(self):
        (self.castle / "ignored").write_text("private")
        self.push("ignored/item")
        self.refuse("overwrite")

    def test_ignored_directory_blocks_file(self):
        (self.castle / "ignored").mkdir()
        (self.castle / "ignored/private").write_text("keep")
        self.push("ignored")
        self.refuse("overwrite")

    def test_unrelated_ignored_file_is_preserved(self):
        local = self.castle / "ignored"
        local.write_text("keep")
        self.push()
        result = self.invoke()
        self.assertEqual(result.returncode, 0, result)
        self.assertEqual(local.read_text(), "keep")

    def test_change_during_fetch(self):
        self.push("home/file", "remote")
        old = self.git(self.castle, "rev-parse", "HEAD")
        hook = self.castle / ".git/hooks/reference-transaction"
        hook.write_text('#!/bin/sh\nif test "$1" = committed; then echo edit >home/file; fi\n')
        hook.chmod(0o700)
        result = self.invoke()
        self.assertEqual(result.returncode, 1, result)
        self.assertIn("uncommitted", result.stderr)
        self.assertEqual(self.git(self.castle, "rev-parse", "HEAD"), old)
        self.assertEqual((self.castle / "home/file").read_text(), "edit\n")

    def test_interrupted_operation(self):
        (self.castle / ".git/rebase-merge").mkdir()
        self.refuse("in progress")

    def test_detached(self):
        self.git(self.castle, "checkout", "--detach")
        self.refuse("detached")

    def test_tracking(self):
        c = self.castle
        self.git(c, "branch", "--unset-upstream")
        self.refuse("upstream")
        self.git(c, "config", "branch.main.remote", "other")
        self.git(c, "config", "branch.main.merge", "refs/heads/main")
        self.refuse("upstream")
        self.git(c, "config", "branch.main.remote", "origin")
        self.git(c, "config", "--add", "branch.main.merge", "refs/heads/other")
        self.refuse("upstream")

    def test_fetch_failures_with_stale_refs(self):
        self.push()
        self.git(self.castle, "fetch", "origin")
        self.git(self.remote, "update-ref", "-d", "refs/heads/main")
        self.refuse("fetch failed")
        self.remote.rename(self.home / "offline")
        self.refuse("fetch failed")

    def test_dirty_submodule(self):
        c = self.castle
        self.git(c, "submodule", "add", str(self.remote), "module")
        self.git(c, "commit", "-qm", "add submodule")
        self.git(c, "config", "submodule.module.ignore", "all")
        (c / "module/home/file").write_text("dirty")
        self.refuse("dirty submodule")

    def test_hidden_modifications(self):
        self.git(self.castle, "update-index", "--assume-unchanged", "home/file")
        (self.castle / "home/file").write_text("hidden")
        self.refuse("assume-unchanged")

    def test_symbolic_tracking_ref(self):
        self.git(self.castle, "symbolic-ref", "refs/remotes/origin/main", "refs/heads/main")
        self.push()
        self.refuse("upstream")

    def test_environment_override(self):
        self.env["GIT_DIR"] = str(self.castle / ".git")
        self.refuse("overrides")

    def test_wrong_root(self):
        self.git(self.castle.parent, "init", "-q")
        self.identity(self.castle.parent)
        self.commit(self.castle.parent, "outer", "parent")
        (self.castle / ".git").rename(self.home / "saved")
        self.refuse("root")


if __name__ == "__main__":
    unittest.main()
