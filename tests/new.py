"""Exercise new and generate with disposable homes and local-only Git."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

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

    def test_empty_castle(self):
        result = self.invoke("new", "my work", "-q")
        self.assertEqual((result.stdout, result.stderr), ("", ""))
        repo = self.repos / "my work"
        self.assertEqual({p.name for p in repo.iterdir()}, {".git", "home", "README.md"})
        self.assertIn("home/", (repo / "README.md").read_text())
        self.assertEqual(list((repo / "home").iterdir()), [])
        for args in (("remote",), ("ls-files",), ("rev-list", "--all")):
            self.assertEqual(subprocess.check_output(["git", *args], cwd=repo, env=self.env), b"")

    def test_shared_directory_round_trip(self):
        self.invoke("generate", "--subdir", "work")
        repo = self.repos / "work"
        shared = repo / "home/.config"
        self.assertEqual((repo / ".homezick_subdir").read_bytes(), b".config\n")
        self.assertEqual(list(shared.iterdir()), [])
        (shared / "nvim").mkdir()
        dest = self.home / ".config"
        dest.mkdir()
        (dest / "keep").write_text("local")
        self.invoke("link", "work")
        self.assertFalse(dest.is_symlink())
        self.assertTrue((dest / "nvim").is_symlink())
        self.assertTrue((dest / "nvim").samefile(shared / "nvim"))
        self.invoke("unlink", "work")
        self.assertEqual(list(dest.iterdir()), [dest / "keep"])
        self.assertEqual((dest / "keep").read_text(), "local")

    def test_external_parent_and_custom_share(self):
        for command, parent in (("new", "my src"), ("generate", self.home / "src")):
            self.invoke(command, "work", parent, "--subdir=.local/share")
            repo = self.home / parent / "work"
            self.assertTrue((repo / "home/.local/share").is_dir())
            self.assertEqual((repo / ".homezick_subdir").read_bytes(), b".local/share\n")
            self.invoke(command, "work", parent, status=1)
        self.assertFalse(self.repos.exists())
        self.invoke("list", "work", status=1)

    def test_previews_and_usage_errors(self):
        for command in ("new", "generate"):
            result = self.invoke("-q", command, "work", "--subdir", "-d", PATH="/nonexistent")
            self.assertIn(str(self.repos / "work"), result.stdout)
            self.assertIn("home/.config", result.stdout)
            self.invoke(command, "work", "src", "--dry-run")
            self.invoke(command, "work", "--subdir=", status=2)
            self.invoke(command, "work", "--subdir", "--subdir=x", status=2)
            self.invoke(command, "work", "-f", status=2)
        self.invoke("add", "--subdir", "repo", status=2)
        self.assertEqual(list(self.home.iterdir()), [])

    def test_traversal_collisions_and_symlinks(self):
        for share in ("../outside", "/tmp", "a/../b", ".homezick", ".git", "x\nbad"):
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
        fake.write_text("#!/bin/sh\nexit 17\n")
        fake.chmod(0o700)
        for env in (dict(PATH=str(self.home)), dict(PATH="/nonexistent"),
                    dict(GIT_DIR=str(self.home / "redirected"))):
            self.invoke("new", "work", status=1, **env)
            self.assertEqual(list(self.repos.iterdir()), [])
        self.assertFalse((self.home / "redirected").exists())


if __name__ == "__main__":
    unittest.main()
