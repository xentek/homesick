"""Exercise new and generate with disposable homes and local-only Git."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

MESSAGE = b"# replace this file with one or more dotfiles or directories.\n"
BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class NewTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.repos = self.home / ".homezick/repos"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(HOME=str(self.home), GIT_CONFIG_NOSYSTEM="1",
                        GIT_CONFIG_GLOBAL=os.devnull, GIT_ALLOW_PROTOCOL="")

    def invoke(self, *args, status=0, **env):
        command = [BINARY, *args]
        if "KCOV_DIR" in self.env and "PATH" not in env:
            command = ["kcov", "--skip-solibs", f"--include-path={SRC}",
                       "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", self.env["KCOV_DIR"], *command]
        result = subprocess.run(command, env={**self.env, **env}, cwd=self.home,
                                stdin=subprocess.DEVNULL, text=True, capture_output=True)
        self.assertEqual(result.returncode, status, result)
        if status:
            self.assertEqual(result.stdout, "")
            self.assertTrue(result.stderr)
        return result

    def check_marker(self, repo, subdir=None):
        target = repo / "home"
        if subdir:
            self.assertEqual(list(target.iterdir()), [target / subdir])
            target /= subdir
        marker = target / ".homezick-example"
        self.assertEqual(list(target.iterdir()), [marker])
        self.assertEqual(marker.read_bytes(), MESSAGE)
        self.assertEqual(marker.stat().st_mode & 0o777, 0o600)
        for directory in (repo, repo / "home", target):
            self.assertEqual(directory.stat().st_mode & 0o777, 0o700)
        self.assertTrue((repo / ".git").is_dir())
        self.assertFalse((repo / "README.md").exists())

    def test_plain_castle(self):
        result = self.invoke("new", "my-work", "-q")
        self.assertEqual((result.stdout, result.stderr), ("", ""))
        repo = self.repos / "my-work"
        self.assertEqual({p.name for p in repo.iterdir()}, {".git", "home"})
        self.check_marker(repo)
        example = self.home / ".homezick-example"
        self.assertFalse(example.is_symlink())
        self.invoke("link", "my-work")
        self.assertTrue(example.is_symlink())
        self.assertTrue(example.samefile(repo / "home/.homezick-example"))
        self.assertEqual(example.read_bytes(), MESSAGE)
        self.assertFalse((self.home / ".homezick").is_symlink())
        self.invoke("unlink", "my-work")
        self.assertFalse(example.is_symlink())
        self.check_marker(repo)
        example.write_text("keep")
        self.invoke("link", "my-work", "--skip")
        self.assertFalse(example.is_symlink())
        self.assertEqual(example.read_text(), "keep")
        (repo / "home/.homezick").write_bytes(MESSAGE)
        self.invoke("link", "my-work", "--force", status=1)
        self.assertTrue(self.repos.is_dir())
        for args in (("remote",), ("ls-files",), ("rev-list", "--all")):
            self.assertEqual(subprocess.check_output(["git", *args], cwd=repo, env=self.env), b"")

    def test_shared_directory_round_trip(self):
        self.invoke("generate", "--subdir", "work")
        repo = self.repos / "work"
        shared = repo / "home/.config"
        self.assertEqual((repo / ".homezick_subdir").read_bytes(), b".config\n")
        self.check_marker(repo, ".config")
        self.assertEqual((repo / ".homezick_subdir").stat().st_mode & 0o777, 0o600)
        (shared / "nvim").mkdir()
        dest = self.home / ".config"
        dest.mkdir()
        (dest / "keep").write_text("local")
        self.invoke("link", "work")
        self.assertFalse(dest.is_symlink())
        self.assertTrue((dest / ".homezick-example").is_symlink())
        self.assertTrue((dest / ".homezick-example").samefile(shared / ".homezick-example"))
        self.assertEqual((shared / ".homezick-example").read_bytes(), MESSAGE)
        self.assertTrue((dest / "nvim").is_symlink())
        self.assertTrue((dest / "nvim").samefile(shared / "nvim"))
        self.invoke("unlink", "work")
        self.assertEqual(list(dest.iterdir()), [dest / "keep"])
        self.assertEqual((dest / "keep").read_text(), "local")

    def test_link_creates_missing_private_shared_parent(self):
        self.invoke("new", "work", "--subdir=.local")
        dest = self.home / ".local"
        self.assertFalse(dest.exists())
        self.invoke("link", "work")
        self.assertFalse(dest.is_symlink())
        self.assertEqual(dest.stat().st_mode & 0o777, 0o700)
        self.assertTrue((dest / ".homezick-example").is_symlink())
        self.assertEqual((dest / ".homezick-example").read_bytes(), MESSAGE)
        self.invoke("unlink", "work")
        self.assertEqual(list(dest.iterdir()), [])
        self.check_marker(self.repos / "work", ".local")

    def test_explicit_parent_without_share(self):
        self.invoke("new", "work", self.home / "src")
        repo = self.home / "src/work"
        self.check_marker(repo)
        self.assertFalse((repo / ".homezick_subdir").exists())

    def test_external_parent_and_custom_share(self):
        for command, parent in (("new", "my src"), ("generate", self.home / "src")):
            self.invoke(command, "work", parent, "--subdir=.local")
            repo = self.home / parent / "work"
            self.check_marker(repo, ".local")
            self.assertEqual((repo / ".homezick_subdir").read_bytes(), b".local\n")
            self.invoke(command, "work", parent, status=1)
        self.assertFalse(self.repos.exists())
        self.invoke("list", "work", status=1)

    def test_previews_and_usage_errors(self):
        for command in ("new", "generate"):
            result = self.invoke("-q", command, "work", "--subdir", "-d", PATH="/nonexistent")
            self.assertIn(str(self.repos / "work"), result.stdout)
            self.assertIn("home/.config/.homezick-example", result.stdout)
            self.assertNotIn("README.md", result.stdout)
            self.invoke(command, "work", "src", "--dry-run")
            self.invoke(command, "work", "--subdir=", status=2)
            self.invoke(command, "work", "--subdir", "--subdir=x", status=2)
            self.invoke(command, "work", "-f", status=2)
        self.invoke("add", "--subdir", "repo", status=2)
        self.assertEqual(list(self.home.iterdir()), [])

    def test_traversal_collisions_and_symlinks(self):
        for share in ("visible", ".local/share", "../outside", "/tmp", "a/../b", ".homezick", ".git", "x\nbad"):
            self.invoke("new", "work", "--subdir=" + share, status=1)
        self.invoke("new", "../outside", status=1)
        self.invoke("new", "work", "src/../outside", status=1)
        old = self.home / ".homesick/repos/work"
        old.mkdir(parents=True)
        self.invoke("new", "work", status=1)
        self.assertFalse(self.repos.exists())
        self.repos.mkdir(parents=True)
        (self.repos / "exists").mkdir()
        (self.repos / "link").symlink_to(old)
        (self.home / "alias").symlink_to(old)
        self.invoke("new", "exists", status=1)
        self.invoke("new", "link", status=1)
        self.invoke("generate", "other", "alias/nested", status=1)
        self.assertEqual(list(old.iterdir()), [])
        self.assertEqual(list((self.repos / "exists").iterdir()), [])

    def test_git_failure_never_publishes_a_partial_castle(self):
        fake = self.home / "git"
        fake.write_text("#!/bin/sh\n/bin/cat home/.homezick-example > \"$HOME/before-init\"\nexit 17\n")
        fake.chmod(0o700)
        for env in (dict(PATH=str(self.home)), dict(PATH="/nonexistent"),
                    dict(GIT_DIR=str(self.home / "redirected"))):
            self.invoke("new", "work", status=1, **env)
            self.assertEqual(list(self.repos.iterdir()), [])
        self.assertEqual((self.home / "before-init").read_bytes(), MESSAGE)
        self.assertFalse((self.home / "redirected").exists())


if __name__ == "__main__":
    unittest.main()
