"""Exercise migration in disposable homes."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class MigrationTests(unittest.TestCase):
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
        self.old = self.home / ".homesick/repos"
        self.new = self.home / ".homezick/repos"
        self.repo = self.old / "my-work"
        (self.repo / "home/.config").mkdir(parents=True)
        (self.repo / ".homesick_subdir").write_text(".config\n")
        (self.repo / "home/.config/tool").write_text("original")
        (self.repo / "home/.bashrc").write_text("shell")
        self.link = self.home / ".bashrc"
        self.link.symlink_to(self.repo / "home/.bashrc")
        (self.home / ".config").mkdir()
        self.tool = self.home / ".config/tool"
        self.tool.symlink_to("../.homesick/repos/my-work/home/.config/tool")

    def invoke(self, *args, answer="yes\n", status=1, **env):
        cmd = [BINARY, "migrate", *args]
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

    def test_preview_and_confirmation(self):
        preview = self.invoke("-q", "--dry-run", status=0)
        for text in ("Rename", "Move", "Retarget ~/.config/tool", "Ruby Homesick", "git status"):
            self.assertIn(text, preview.stdout)
        self.assertNotIn("[y/N]", preview.stderr)
        for answer in ("", "yes", "no\n"):
            self.assertIn("[y/N]", self.invoke("-q", answer=answer).stderr)
        self.assertFalse(self.new.parent.exists())
        self.assertTrue((self.repo / ".homesick_subdir").exists())
        self.assertEqual(self.tool.read_text(), "original")
        self.invoke("extra", status=2)
        self.invoke("-f", status=2)

    def test_mixed_stores_and_dirty_checkout(self):
        other = self.new / "other"
        other.mkdir(parents=True)
        (other / ".homesick_subdir").write_text("")
        for file in ("home/foreign", "home/local", "home/unlinked", "home/.config/.homesick_subdir", ".homesickrc"):
            (self.repo / file).write_text("keep")
        (self.home / "foreign").symlink_to("something-else")
        (self.home / "local").write_text("mine")
        self.git(self.repo, "init", "-qb", "main")
        self.git(self.repo, "add", ".")
        self.git(self.repo, "commit", "-qm", "initial")
        (self.repo / "home/.bashrc").write_text("staged")
        self.git(self.repo, "add", "home/.bashrc")
        (self.repo / "home/.bashrc").write_text("unstaged")
        index = self.git(self.repo, "ls-files", "-s")
        head = self.git(self.repo, "rev-parse", "HEAD")
        self.invoke(status=0, answer="Y\n")
        moved = self.new / self.repo.name
        self.assertFalse(self.repo.exists())
        self.assertEqual(index, self.git(moved, "ls-files", "-s"))
        self.assertEqual(head, self.git(moved, "rev-parse", "HEAD"))
        self.assertIn(b" D .homesick_subdir", self.git(moved, "status", "--short"))
        self.assertEqual((moved / ".homezick_subdir").read_text(), ".config\n")
        self.assertTrue((other / ".homezick_subdir").exists())
        for file in ("home/.config/.homesick_subdir", ".homesickrc"):
            self.assertEqual((moved / file).read_text(), "keep")
        self.assertEqual(os.readlink(self.home / "foreign"), "something-else")
        self.assertEqual((self.home / "local").read_text(), "mine")
        self.assertFalse(os.path.lexists(self.home / "unlinked"))
        self.assertEqual(self.link.read_text(), "unstaged")
        self.assertEqual(self.tool.resolve(), moved / "home/.config/tool")
        self.assertIn("Nothing to migrate", self.invoke(status=0, answer="").stdout)

    def test_preflight_every_castle(self):
        later = self.old / "z"
        later.mkdir()
        (self.new / "z").mkdir(parents=True)
        self.assertIn("collision", self.invoke().stderr)
        (self.new / "z").rmdir()
        for name in (".homesick_subdir", ".homezick_subdir"):
            (later / name).touch()
        self.assertIn("collision", self.invoke().stderr)
        self.assertTrue((self.repo / ".homesick_subdir").exists())
        self.assertEqual(self.link.read_text(), "shell")

    def test_unsafe_metadata_and_worktrees(self):
        for path in (self.new.parent, self.old / "linked", self.repo / ".git", self.repo / ".homezick_subdir"):
            path.symlink_to(self.home)
            self.assertNotIn("[y/N]", self.invoke().stderr)
            path.unlink()
        git = self.repo / ".git"
        git.write_text("gitdir: elsewhere\n")
        self.assertIn("worktrees", self.invoke().stderr)
        git.unlink()
        (git / "worktrees").mkdir(parents=True)
        self.assertIn("worktrees", self.invoke().stderr)
        self.assertFalse(self.new.exists())

    def test_shared_parent_cannot_redirect_migration(self):
        shared = self.tool.parent
        shared.rename(self.home / "real")
        shared.symlink_to("real")
        self.assertNotIn("[y/N]", self.invoke().stderr)
        self.assertFalse(self.new.exists())

    def test_link_changed_while_waiting_for_confirmation(self):
        with subprocess.Popen([BINARY, "migrate"], cwd=self.home, env=self.env,
                              stdin=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
            prompt = b""
            while not prompt.endswith(b"[y/N] "):
                chunk = proc.stderr.read(1)
                self.assertTrue(chunk, prompt)
                prompt += chunk
            self.link.unlink()
            self.link.write_text("replacement")
            _, err = proc.communicate(b"yes\n", timeout=10)
        self.assertEqual(proc.returncode, 1)
        self.assertIn(b"plan changed", err)
        self.assertFalse(self.new.exists())
        self.assertEqual(self.link.read_text(), "replacement")

    def test_resume_after_manual_recovery_of_interrupted_move(self):
        moved = self.new / self.repo.name
        self.new.mkdir(parents=True)
        (self.repo / ".homesick_subdir").rename(self.repo / ".homezick_subdir")
        self.repo.rename(moved)
        self.link.unlink()
        self.link.symlink_to(moved / "home/.bashrc")
        self.assertFalse(self.tool.exists())
        # Restore the checkout as described in the README. One link already
        # points at the new location and must not be replaced again.
        moved.rename(self.repo)
        preview = self.invoke("-d", status=0).stdout
        self.assertNotIn(".bashrc", preview)
        self.assertIn(".config/tool", preview)
        self.invoke(status=0)
        self.assertEqual(self.link.read_text(), "shell")
        self.assertEqual(self.tool.read_text(), "original")

    @unittest.skipIf(os.geteuid() == 0, "root bypasses directory permissions")
    def test_rollback_when_a_later_link_cannot_be_replaced(self):
        self.tool.parent.chmod(0o500)
        try:
            self.assertIn("Rolling back", self.invoke().stderr)
        finally:
            self.tool.parent.chmod(0o700)
        self.assertTrue((self.repo / ".homesick_subdir").exists())
        self.assertEqual(self.link.read_text(), "shell")
        self.assertEqual(self.tool.read_text(), "original")
        self.invoke(status=0)


if __name__ == "__main__":
    unittest.main()
