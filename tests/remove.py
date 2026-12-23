"""Remove only disposable clones of a local origin. Never use the caller's HOME."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class RemoveTests(unittest.TestCase):
    def git(self, cwd, *args):
        return subprocess.check_output(["git", *args], cwd=cwd, env=self.env, stderr=subprocess.PIPE)

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve()
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(HOME=str(self.home), GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_TERMINAL_PROMPT="0", GIT_ALLOW_PROTOCOL="file",
                        GIT_AUTHOR_NAME="Tester", GIT_AUTHOR_EMAIL="test@example.org",
                        GIT_COMMITTER_NAME="Tester", GIT_COMMITTER_EMAIL="test@example.org")
        self.origin = self.home / "origin"
        self.git(self.home, "init", "-qb", "main", self.origin)
        (self.origin / "home/.config").mkdir(parents=True)
        for name in ("home/file", "home/other", "home/.config/tool"):
            (self.origin / name).write_text("original")
        (self.origin / ".homezick_subdir").write_text(".config\n")
        (self.origin / ".gitignore").write_text("ignored\n")
        self.git(self.origin, "add", ".")
        self.git(self.origin, "commit", "-qm", "initial")
        self.repo = self.home / ".homezick/repos/my-work"
        self.git(self.home, "clone", "-q", self.origin, self.repo)
        self.link = self.home / "file"
        self.link.symlink_to(self.repo / "home/file")
        self.shared = self.home / ".config"
        self.shared.mkdir()
        (self.shared / "keep").write_text("local")
        (self.shared / "tool").symlink_to("../.homezick/repos/my-work/home/.config/tool")
        (self.home / "other").symlink_to(self.shared / "keep")

    def invoke(self, *args, answer="yes\n", status=1, **env):
        cmd = [BINARY, *args]
        if "KCOV_DIR" in self.env and "PATH" not in env:
            cmd = ["kcov", "--skip-solibs", f"--include-path={SRC}",
                   "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", self.env["KCOV_DIR"], *cmd]
        result = subprocess.run(cmd, input=answer, capture_output=True, cwd=self.home,
                                env={**self.env, **env}, text=True, timeout=30)
        self.assertEqual(result.returncode, status, result)
        if status:
            self.assertTrue(result.stderr)
            self.assertEqual(result.stdout, "")
        return result

    def refuse(self, **env):
        result = self.invoke("remove", self.repo.name, **env)
        self.assertNotIn("[y/N]", result.stderr)
        self.assertTrue(self.repo.is_dir())
        self.assertTrue(self.link.is_symlink())
        self.assertTrue((self.shared / "tool").is_symlink())
        return result.stderr

    def test_preview_and_cancellation(self):
        index = (self.repo / ".git/index").read_bytes()
        for alias in ("remove", "destroy", "rm"):
            result = self.invoke(alias, self.repo.name, "-q", "-d", status=0, GIT_ALLOW_PROTOCOL="")
            self.assertIn(str(self.repo), result.stdout)
            self.assertIn("~/.config/tool", result.stdout)
            self.assertIn("~/file", result.stdout)
            self.assertNotIn("~/other", result.stdout)
            self.assertIn("offline", result.stdout)
            self.assertFalse(result.stderr)
        for answer in ("", "\n", "no\n", "yes"):
            result = self.invoke("remove", self.repo.name, answer=answer)
            self.assertIn("[y/N]", result.stderr)
            self.assertIn("cancelled", result.stderr)
        self.assertEqual(index, (self.repo / ".git/index").read_bytes())
        self.assertTrue(self.link.is_symlink())
        self.assertTrue((self.shared / "tool").is_symlink())

    def test_confirmed_removal_preserves_other_links_and_origin(self):
        head = self.git(self.origin, "rev-parse", "HEAD")
        result = self.invoke("-q", "rm", self.repo.name, status=0)
        self.assertIn(str(self.repo), result.stderr)
        self.assertIn("[y/N]", result.stderr)
        self.assertFalse(self.repo.exists())
        self.assertFalse(self.link.is_symlink())
        self.assertFalse((self.shared / "tool").is_symlink())
        self.assertTrue((self.home / "other").is_symlink())
        self.assertEqual((self.home / "other").read_text(), "local")
        self.assertEqual(self.git(self.origin, "rev-parse", "HEAD"), head)

    def test_legacy(self):
        legacy = self.home / ".homesick/repos/legacy"
        self.git(self.home, "clone", "-q", self.origin, legacy)
        self.invoke("destroy", "legacy", status=0, answer="y\n")
        self.assertFalse(legacy.exists())
        self.assertTrue(self.link.is_symlink())
        self.assertTrue(self.repo.exists())

    def test_local_changes_and_force(self):
        path = self.repo / "home/file"
        path.write_text("local")
        self.refuse()
        self.invoke("remove", "--force", self.repo.name, status=2)
        self.git(self.repo, "add", ".")
        self.refuse()
        self.git(self.repo, "commit", "-qm", "private")
        self.refuse()
        self.assertEqual(self.link.read_text(), "local")

    def test_untracked_ignored_and_stashed(self):
        path = self.repo / "extra"
        path.write_text("local")
        self.refuse()
        path.rename(self.repo / "ignored")
        self.assertIn("Ignored", self.refuse())
        self.git(self.repo, "stash", "push", "-a")
        self.assertIn("stash", self.refuse())
        self.assertTrue(self.git(self.repo, "stash", "list"))

    def test_branch_tag_and_worktree(self):
        self.git(self.repo, "branch", "private")
        self.refuse()
        self.git(self.repo, "branch", "-D", "private")
        self.git(self.repo, "tag", "private")
        self.refuse()
        self.git(self.repo, "tag", "-d", "private")
        self.git(self.repo, "worktree", "add", "--detach", self.home / "second")
        self.refuse()
        self.assertTrue((self.home / "second/home/file").is_file())

    def test_hidden_changes_locks_and_unfinished_operations(self):
        for marker in ("MERGE_HEAD", "index.lock", "rebase-merge", "refs/heads/main.lock"):
            path = self.repo / ".git" / marker
            path.touch()
            self.refuse()
            path.unlink()
        self.git(self.repo, "update-index", "--skip-worktree", "home/file")
        self.link.write_text("hidden")
        self.refuse()
        self.assertEqual(self.link.read_text(), "hidden")

    def test_no_independent_backup(self):
        self.refuse(PATH="/nonexistent")
        self.refuse(GIT_DIR=str(self.repo / ".git"))
        self.origin.rename(self.home / "offline")
        self.refuse()
        self.git(self.repo, "remote", "set-url", "origin", ".")
        self.refuse()

    def test_duplicate_and_unsafe_parent(self):
        duplicate = self.home / ".homesick/repos" / self.repo.name
        duplicate.mkdir(parents=True)
        self.refuse()
        duplicate.rmdir()
        self.shared.rename(self.home / "real")
        self.shared.symlink_to(self.home / "real")
        self.refuse()

    def test_merge_conflict(self):
        self.git(self.repo, "checkout", "-qb", "topic")
        self.link.write_text("topic")
        self.git(self.repo, "commit", "-qam", "topic")
        self.git(self.repo, "checkout", "-q", "main")
        self.link.write_text("main")
        self.git(self.repo, "commit", "-qam", "main")
        with self.assertRaises(subprocess.CalledProcessError):
            self.git(self.repo, "merge", "topic")
        self.refuse()
        self.assertTrue(self.git(self.repo, "ls-files", "-u"))

    def test_dirty_submodule(self):
        self.git(self.repo, "submodule", "add", "-q", self.origin, "module")
        self.git(self.repo, "commit", "-qm", "track submodule")
        private = self.repo / "module/home/file"
        private.write_text("private")
        self.refuse()
        self.assertEqual(private.read_text(), "private")

    def test_origin_changed_since_clone(self):
        self.git(self.origin, "commit", "--allow-empty", "-qm", "changed")
        self.refuse()

    @unittest.skipIf(os.geteuid() == 0, "root bypasses parent permissions")
    def test_partial_unlink_failure_keeps_checkout(self):
        # .config/tool sorts before file. Only the first parent is writable.
        self.home.chmod(0o500)
        try:
            result = self.invoke("remove", self.repo.name)
        finally:
            self.home.chmod(0o700)
        self.assertIn("unlinking 1 of 2", result.stderr)
        self.assertFalse((self.shared / "tool").is_symlink())
        self.assertTrue(self.link.is_symlink())
        self.assertTrue(self.repo.is_dir())

    def change_during_confirmation(self, change):
        with subprocess.Popen([BINARY, "remove", self.repo.name], cwd=self.home, env=self.env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
            try:
                prompt = b""
                while not prompt.endswith(b"[y/N] "):
                    byte = proc.stderr.read(1)
                    self.assertTrue(byte, prompt)
                    prompt += byte
                change()
                proc.communicate(b"yes\n", timeout=15)
                self.assertEqual(proc.returncode, 1)
            finally:
                if proc.poll() is None:
                    proc.kill()
        self.assertTrue(self.repo.is_dir())
        self.assertTrue((self.shared / "tool").is_symlink())

    def test_recheck_after_confirmation(self):
        self.change_during_confirmation(lambda: self.link.write_text("changed while waiting"))
        self.assertTrue(self.link.is_symlink())
        self.assertEqual(self.link.read_text(), "changed while waiting")

    def test_changed_link_cancels_before_any_unlink(self):
        def replace_link():
            self.link.unlink()
            self.link.symlink_to(self.shared / "keep")

        self.change_during_confirmation(replace_link)
        self.assertTrue(self.link.samefile(self.shared / "keep"))

    def test_unreachable_private_commit(self):
        self.link.write_text("local")
        self.git(self.repo, "commit", "-qam", "local")
        self.git(self.repo, "reset", "--keep", "HEAD^")
        self.assertIn("Unreachable", self.refuse())



if __name__ == "__main__":
    unittest.main()
