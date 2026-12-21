"""Offline doctor checks in disposable homes with controlled PATH."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

BINARY = Path(sys.argv.pop(1)).resolve()
SRC = Path(__file__).resolve().parents[1] / "src"


class DoctorTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.home = self.root / "home"
        self.home.mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        (self.bin / "homezick").symlink_to(BINARY)
        self.env = {"HOME": str(self.home), "PATH": str(self.bin), "SHELL": "/bin/sh"}
        for name in ("uname id stat mkdir mktemp curl jq awk grep gzip tar chmod ln mv rm readlink sha256sum").split():
            (self.bin / name).symlink_to("/bin/sh")
        self.tool("git", '[ "$*" = "fetch -h" ] || exit 44\nprintf "%s\\n" "  --[no-]porcelain machine readable"\nexit 129\n')
        self.tool("cosign", '[ "$*" = version ] || exit 44\nprintf "%s\\n" "GitVersion:    v3.1.7"\n')

    def tool(self, name, content):
        file = self.bin / name
        if file.is_symlink():
            file.unlink()
        file.write_text("#!/bin/sh\nset -eu\n" + content)
        file.chmod(0o700)

    def run_doctor(self, *args, status=0, coverage=True):
        command = [str(BINARY), "doctor", *args]
        if coverage and os.environ.get("KCOV_DIR"):
            command = [shutil.which("kcov"), "--skip-solibs", f"--include-path={SRC}",
                       "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", os.environ["KCOV_DIR"], *command]
        result = subprocess.run(command, env=self.env, cwd=self.root,
                                capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, status, result)
        if status == 2:
            self.assertIn("Usage:", result.stderr)
        else:
            self.assertIn("Summary:", result.stdout)
        return result.stdout

    def castle(self, store, name):
        repo = self.home / store / "repos" / name
        (repo / "home/.config").mkdir(parents=True)
        (repo / ".git").mkdir()
        (repo / "home/.config/tool").write_text("data")
        (repo / (store + "_subdir")).write_text(".config\n")
        return repo

    def test_fresh_install_optional_components(self):
        out = self.run_doctor()
        for value in ("normal on a fresh installation", "RubyGems unavailable", "shim absent",
                      "Git fetch supports --porcelain", "Cosign 3 available", "0 actionable problems"):
            self.assertIn(value, out)
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertEqual(self.run_doctor("--quiet"), out)
        for args in (("work",), ("--dry-run",)):
            self.run_doctor(*args, status=2)

    def test_mixed_castles_and_owned_broken_link(self):
        repo = self.castle(".homesick", "legacy")
        self.castle(".homezick", "current")
        (self.home / ".config").mkdir()
        (repo / "home/.config/broken").symlink_to("missing")
        (self.home / ".config/broken").symlink_to(repo / "home/.config/broken")
        (repo / ".homesickrc").write_text("raise 'must never read'")
        (repo / ".git/worktrees").mkdir()
        out = self.run_doctor()
        self.assertIn("~/.homesick/repos/legacy: valid", out)
        self.assertIn("~/.homezick/repos/current: valid", out)
        self.assertIn("owned link ~/.config/broken is broken", out)
        self.assertIn("linked worktrees present", out)
        self.assertTrue((self.home / ".config/broken").is_symlink())
        self.assertFalse((self.home / ".config/tool").exists())

    def test_duplicate_manifest_and_unsafe_shared_parent(self):
        repo = self.castle(".homesick", "work")
        self.castle(".homezick", "work")
        (repo / ".homezick_subdir").write_text(".other\n")
        (self.home / ".config").symlink_to(self.root)
        out = self.run_doctor(status=1)
        for text in ("duplicate castle name", "ConflictingManifests", "unsafe or inaccessible shared parent"):
            self.assertIn(text, out)
        self.assertTrue((self.home / ".config").is_symlink())
        self.assertEqual((repo / ".homezick_subdir").read_text(), ".other\n")

    def test_unsafe_store_missing_home_and_permissions(self):
        (self.home / ".homesick").symlink_to("missing")
        repo = self.home / ".homezick/repos/no-home"
        repo.mkdir(parents=True)
        out = self.run_doctor(status=1)
        self.assertIn("~/.homesick must be a real directory", out)
        self.assertIn("no-home: invalid home/", out)
        (self.home / ".homesick").unlink()
        if os.geteuid() != 0:
            repo.chmod(0)
            try:
                self.assertIn("inaccessible castle", self.run_doctor(status=1))
            finally:
                repo.chmod(0o700)

    def test_missing_dependencies_and_invalid_home(self):
        self.env["HOME"] = "relative"
        self.env.pop("SHELL")
        (self.bin / "git").unlink()
        (self.bin / "cosign").unlink()
        (self.bin / "curl").unlink()
        (self.bin / "sha256sum").unlink()
        self.env["GIT_DIR"] = "private-value"
        out = self.run_doctor(status=1)
        for text in ("HOME must be", "git (add", "Git environment redirects", "SHELL (open) missing",
                     "cosign (installer only) missing", "curl (installer only) missing", "sha256sum or shasum missing"):
            self.assertIn(text, out)
        self.assertNotIn("private-value", out)

    def test_unrecognized_commands_never_run(self):
        other = self.root / "other"
        other.mkdir()
        for name in ("homezick", "homesick"):
            executable = other / name
            executable.write_text("#!/bin/sh\n: > invoked\n")
            executable.chmod(0o700)
        self.env["PATH"] = f"{other}:{self.bin}"
        out = self.run_doctor(status=1)
        self.assertIn("PATH selects a different executable", out)
        self.assertIn("different executable or shim", out)
        self.assertFalse((self.root / "invoked").exists())
        self.env["PATH"] = str(other)
        (other / "homezick").unlink()
        self.assertIn("homezick missing from PATH", self.run_doctor(status=1))

    def test_shim_gem_and_old_verifier(self):
        local = self.home / ".local/bin"
        local.mkdir(parents=True)
        (local / "homezick").symlink_to(BINARY)
        shim = local / "homesick"
        shim.symlink_to("homezick")
        self.env["PATH"] = f"{local}:{self.bin}"
        self.tool("gem", '[ "$*" = "list --local --exact --installed homesick --norc" ] || exit 44\nprintf "true\\n"\n')
        self.tool("rbenv", "exit 1\n")
        self.tool("cosign", 'printf "GitVersion:    v2.6.0\\n"\n')
        out = self.run_doctor()
        for text in ("shim resolves to this Homezick", "this Homezick", "gem installed", "rbenv rehash", "Could not verify Cosign 3"):
            self.assertIn(text, out)
        shim.unlink()
        shim.symlink_to("missing")
        self.tool("gem", 'printf "false\\n"\nexit 1\n')
        out = self.run_doctor()
        self.assertIn("shim is broken", out)
        self.assertIn("gem absent", out)

    def test_git_feature_probe(self):
        self.tool("git", 'printf "usage: git fetch\\n"\nexit 129\n')
        self.assertIn("Git fetch --porcelain unavailable", self.run_doctor(status=1))
        self.tool("git", 'exit 44\n')
        self.assertIn("Git fetch --porcelain unavailable", self.run_doctor(status=1))

    def test_store_without_repos_and_unsafe_repos(self):
        store = self.home / ".homezick"
        store.mkdir()
        self.assertIn("repos absent; created when needed", self.run_doctor())
        self.assertFalse((store / "repos").exists())
        (store / "repos").symlink_to(self.root)
        self.assertIn("repos unsafe or inaccessible", self.run_doctor(status=1))
        self.assertTrue((store / "repos").is_symlink())

    def test_missing_home_and_invalid_castle_entry(self):
        self.env.pop("HOME")
        self.assertIn("HOME must be", self.run_doctor(status=1))
        self.env["HOME"] = str(self.home)
        repos = self.home / ".homezick/repos"
        repos.mkdir(parents=True)
        (repos / "unsafe").symlink_to(self.root)
        self.assertIn("unsafe castle entry", self.run_doctor(status=1))
        self.assertTrue((repos / "unsafe").is_symlink())


if __name__ == "__main__":
    unittest.main()
