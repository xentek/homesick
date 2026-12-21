"""Exercise tag policy against a disposable Git history."""
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
from release import check_history, git, settings


class ReleaseTests(unittest.TestCase):
    def test_latest(self):
        for suffix, latest, prerelease in [
            ("", "true", "false"),
            ("-rc1", "false", "true"),
            ("+build.2", "false", "false"),
            ("-rc.1+build.2", "false", "true"),
        ]:
            tag = "v1.2.3" + suffix
            self.assertEqual(settings(tag), dict(tag=tag, latest=latest, prerelease=prerelease))

    def test_invalid(self):
        for tag in ["1.2.3", "v1.0", "v01.0.0", "v0.0.1-01", "v1.2.3+", "v1.2.3-a..b"]:
            with self.assertRaises(SystemExit):
                settings(tag)

    def test_history(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.addCleanup(os.chdir, os.getcwd())
            os.chdir(tmp)
            git("init", "-q")
            git("config", "user.name", "Tester")
            git("config", "user.email", "test@example.org")
            git("config", "commit.gpgSign", "false")
            git("config", "tag.gpgSign", "false")
            git("commit", "--allow-empty", "-m", "Initial commit")
            git("tag", "-a", "v0.0.0", "-m", "stub")
            git("commit", "--allow-empty", "-m", "chore: stub")
            first = git("rev-parse", "HEAD")
            git("update-ref", "refs/remotes/origin/main", first)
            # v0.0.0 is on Initial commit, not first; v0.0.0 != "v0.0.0" on first — fails.
            with self.assertRaises(SystemExit):
                check_history(first, "v0.0.0")
            # v0.0.0 is on first; both commits exempt — passes.
            git("tag", "-d", "v0.0.0")
            git("tag", "-a", "v0.0.0", "-m", "stub", first)
            check_history(first, "v0.0.0")
            with self.assertRaises(SystemExit):
                check_history(first, "v1.0.0")
            # Feature commit without tag — fails.
            git("commit", "--allow-empty", "-m", "feat: second")
            with self.assertRaises(SystemExit):
                check_history(git("rev-parse", "HEAD"))
            # Feature commit with tag — passes.
            second = git("rev-parse", "HEAD")
            git("tag", "-a", "v0.0.1-rc1", "-m", "rc")
            git("update-ref", "refs/remotes/origin/main", second)
            check_history(second, "v0.0.1-rc1")
            # Duplicate tag on feature commit — fails.
            git("tag", "-a", "v0.0.1", "-m", "duplicate", second)
            with self.assertRaises(SystemExit):
                check_history(second, "v0.0.1")
            # Feature untagged, but specific tag specified — fails.
            git("tag", "-d", "v0.0.1-rc1")
            git("tag", "-d", "v0.0.1")
            with self.assertRaises(SystemExit):
                check_history(second, "v0.0.1")


if __name__ == "__main__":
    unittest.main()
