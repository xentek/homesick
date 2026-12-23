"""Exercise list and show_path without any remote access."""
import os
from pathlib import Path
import pty
import subprocess
import sys
import tempfile
import unittest

BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class ListTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.current = self.home / ".homezick/repos"
        self.legacy = self.home / ".homesick/repos"
        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith("GIT_") and k != "NO_COLOR"}
        self.env.update(HOME=str(self.home), GIT_CONFIG_NOSYSTEM="1",
                        GIT_CONFIG_GLOBAL=os.devnull, GIT_ALLOW_PROTOCOL="")

    def invoke(self, *args, status=0, **env):
        command = [BINARY, *args]
        if "KCOV_DIR" in self.env and "PATH" not in env:
            command = ["kcov", "--skip-solibs", f"--include-path={SRC}",
                       "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", self.env["KCOV_DIR"], *command]
        result = subprocess.run(command, env={**self.env, **env}, cwd=self.home,
                                text=True, capture_output=True)
        self.assertEqual(result.returncode, status, result)
        if status:
            self.assertEqual(result.stdout, "")
            self.assertTrue(result.stderr)
        return result

    def test_empty_and_missing_never_create_stores(self):
        self.assertEqual(self.invoke("list").stdout, "No castles found.\n")
        self.invoke("show_path", "absent", status=1)
        self.invoke("list", "..", status=1)
        self.invoke("list", "a", "b", status=2)
        self.invoke("list", "--dry-run", status=2)
        self.assertEqual(list(self.home.iterdir()), [])

    def test_script_paths_and_duplicate_warning(self):
        path = self.legacy / "my-work"
        path.mkdir(parents=True)
        for command in ("list", "show_path"):
            result = self.invoke(command, "my-work", PATH="/nonexistent")
            self.assertEqual((result.stdout, result.stderr), (f"{path}\n", ""))
        result = subprocess.check_output(
            ["sh", "-c", 'cd "$("$1" list "my-work")" && pwd -P', "sh", BINARY],
            env=self.env, text=True)
        self.assertEqual(result, f"{path}\n")
        preferred = self.current / path.name
        preferred.mkdir(parents=True)
        result = self.invoke("-q", "show_path", path.name)
        self.assertEqual(result.stdout, f"{preferred}\n")
        self.assertIn(".homesick/repos/my-work", result.stderr)
        self.assertIn(".homezick/repos/my-work", result.stderr)
        rows = self.invoke("list").stdout.splitlines()[1:]
        self.assertEqual(len(rows), 2)
        for row, expected in zip(rows, (preferred, path)):
            self.assertIn(str(expected), row)
            self.assertIn("blocked", row)

    def test_order_and_remote_privacy(self):
        def git(repo, *args):
            subprocess.run(["git", "-C", repo, *args], check=True, env=self.env)

        z = self.current / "z"
        a = self.legacy / "a-castle"
        b = self.current / "b"
        for path in (z, a, b):
            path.mkdir(parents=True)
            git(path, "init", "-q")
        git(z, "remote", "add", "backup", "git@host:user/dots.git")
        git(a, "remote", "add", "backup", "local")
        git(a, "remote", "add", "origin", "https://user:secret@host/dots?token=secret")
        before = {p: p.read_bytes() for p in self.home.rglob("*") if p.is_file()}
        result = self.invoke("list")
        self.assertEqual(result.stderr, "")
        self.assertNotIn("secret", result.stdout)
        self.assertNotIn("\x1b", result.stdout)
        self.assertEqual(result.stdout.splitlines()[1:], [
            f"a-castle\thttps://host/dots\t{a}\tlegacy (can migrate)",
            f"b\t(none)\t{b}\tcurrent",
            f"z\thost:user/dots.git\t{z}\tcurrent",
        ])
        self.assertEqual(self.invoke("show_path", "-q").stdout, result.stdout)
        self.assertEqual(before, {p: p.read_bytes() for p in self.home.rglob("*") if p.is_file()})

    def test_migration_metadata(self):
        path = self.current / "work"
        path.mkdir(parents=True)
        (path / ".homesick_subdir").touch()
        self.assertIn("legacy", self.invoke("list").stdout)
        (path / ".homezick_subdir").touch()
        self.assertIn("blocked (manifest collision)", self.invoke("list").stdout)
        external = self.legacy / "linked"
        external.mkdir(parents=True)
        (external / ".git").write_text("gitdir: ../missing")
        self.assertIn("blocked (external Git directory)", self.invoke("list").stdout)

    def test_terminal_color(self):
        (self.legacy / "work").mkdir(parents=True)
        for extra in ({}, {"NO_COLOR": "1"}):
            master, slave = pty.openpty()
            try:
                subprocess.run([BINARY, "list"], stdout=slave, env={**self.env, **extra}, check=True)
                output = os.read(master, 4096)
                self.assertIn(b"legacy", output)
                self.assertEqual(b"\x1b[33m" in output, not extra)
            finally:
                os.close(master)
                os.close(slave)

    def test_unsafe_store_blocks_fallback(self):
        (self.legacy / "work").mkdir(parents=True)
        self.current.parent.symlink_to(self.legacy.parent)
        self.invoke("list", status=1)
        self.invoke("list", "work", status=1)


if __name__ == "__main__":
    unittest.main()
