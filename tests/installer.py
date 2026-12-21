"""Offline, piped installer tests. PATH contains only fixtures and selected utilities."""
import faulthandler
import hashlib
import io
import json
import os
from pathlib import Path
import pty
import shutil
import subprocess
import tarfile
import tempfile
import select
import time
import sys
import unittest

SCRIPT = (Path(__file__).resolve().parents[1] / "installer.sh").read_bytes()
API = "https://api.github.com/repos/xentek/homezick/releases/latest"
BASE = "https://github.com/xentek/homezick/releases/download/v1.2.3/"
BINARY = b"""#!/bin/sh
# Usage: homezick version
case "$0" in */bin/homezick) [ -z "$BROKEN" ] || exit 1 ;; esac
if [ "$1" = version ]; then echo 'homezick v1.2.3'; else echo "$@"; exit 7; fi
"""


class Installer(unittest.TestCase):
    def tool(self, name, script):
        path = self.tools / name
        with path.open("x") as stream:
            stream.write("#!/bin/sh\nset -eu\n" + script)
        path.chmod(0o755)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.home = self.root / "home with spaces"
        self.home.mkdir(mode=0o700)
        self.local = self.home / ".local/bin"
        self.dest = self.local / "homezick"
        self.tools = self.root / "tools"
        self.tools.mkdir()
        for name in "id mkdir mktemp jq awk grep gzip tar chmod ln mv rm readlink cp cat".split():
            (self.tools / name).symlink_to(shutil.which(name))
        self.sha = "sha256sum" if shutil.which("sha256sum") else "shasum"
        (self.tools / self.sha).symlink_to(shutil.which(self.sha))
        self.tool("uname", 'case "$1" in -s) echo "$OS";; -m) echo "$ARCH";; esac')
        # Normalize the host stat for mocked Linux and Darwin probes.
        stat = shutil.which("stat")
        flags = "-f '%u %Lp'" if os.uname().sysname == "Darwin" else "-c '%u %a'"
        self.tool("stat", f'exec "{stat}" {flags} "$3"')
        self.tool("curl", f'''[ "$1" = -q ]
case " $* " in *" --proto =https --proto-redir =https "*) ;; *) exit 9 ;; esac
while [ "$1" != -o ]; do shift; done
case "$3" in
  {API}) [ -z "$RATE" ] || exit 22; cp release "$2" ;;
  {BASE}*) cp "${{3##*/}}" "$2" ;;
  *) exit 9 ;;
esac
''')
        self.tool("cosign", """[ "$1" = verify-blob ]
[ "$3" = --bundle ]
[ "$5" = --certificate-oidc-issuer ]
[ "$6" = https://token.actions.githubusercontent.com ]
[ "$7" = --certificate-identity ]
[ "$8" = https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/v1.2.3 ]
# Model verifier success/failure, binding the fixture bytes and identity.
[ "$(jq -r .identity "$4")" = "$8" ]
[ "$(jq -r .issuer "$4")" = "$6" ]
cmp "$2" signed-manifest
[ "$(jq -r .valid "$4")" = true ]
""")
        (self.tools / "cmp").symlink_to(shutil.which("cmp"))
        self.fixture()

    def fixture(self, target="linux-x86_64", binary=BINARY, kind=tarfile.REGTYPE):
        self.archive = self.root / f"homezick-v1.2.3-{target}.tar.gz"
        with tarfile.open(self.archive, "w:gz") as archive:
            entry = tarfile.TarInfo("homezick")
            entry.type = kind
            entry.linkname = "elsewhere" if kind == tarfile.SYMTYPE else ""
            entry.size = len(binary)
            archive.addfile(entry, io.BytesIO(binary))
        self.sums = self.root / "SHA256SUMS"
        checksum = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        self.sums.write_text(f"{checksum}  {self.archive.name}\n")
        self.bundle = self.root / "SHA256SUMS.sigstore.json"
        self.bundle.write_text(json.dumps(dict(
            identity="https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/v1.2.3",
            issuer="https://token.actions.githubusercontent.com", valid=True)))
        (self.root / "signed-manifest").write_bytes(self.sums.read_bytes())
        self.release = self.root / "release"
        self.data = dict(tag_name="v1.2.3", draft=False, prerelease=False, assets=[
            dict(name=p.name, browser_download_url=BASE + p.name) for p in (self.archive, self.sums, self.bundle)])
        self.release.write_text(json.dumps(self.data))

    def install(self, answers=None, ok=True, **overrides):
        env = dict(PATH=f"{self.tools}:{self.local}", HOME=str(self.home),
                   OS="Linux", ARCH="x86_64", RATE="", BROKEN="")
        env.update(overrides)
        if answers is None:
            proc = subprocess.run(["/bin/sh"], input=SCRIPT, env=env, cwd=self.root,
                                  start_new_session=True, capture_output=True, timeout=15)
            output = (proc.stdout + proc.stderr).decode()
        else:
            proc, output = self.terminal_install(env, answers)
        self.assertEqual(proc.returncode == 0, ok, output)
        self.assertFalse(list(self.local.glob(".homezick-install.*")))
        self.assertFalse((self.home / ".homezick").exists())
        return output

    def terminal_install(self, env, answers):
        # Give the shell a controlling terminal while its stdin carries the
        # script. Wait for each prompt before sending the corresponding reply.
        (self.root / "installer.sh").write_bytes(SCRIPT)
        master, slave = pty.openpty()
        command = [sys.executable, "-c", """
import os, sys
os.login_tty(int(sys.argv[1]))
os.execv("/bin/sh", ["sh", "-c", "cat installer.sh | /bin/sh"])
""", str(slave)]
        proc = subprocess.Popen(command, cwd=self.root, env=env, pass_fds=(slave,))
        replies = iter(answers.splitlines())
        output = bytearray()
        deadline = time.monotonic() + 15
        try:
            while True:
                if time.monotonic() >= deadline:
                    self.fail(f"Installer timed out. Output was {output!r}")
                if select.select([master], [], [], 0.1)[0]:
                    chunk = os.read(master, 4096)
                    # macOS keeps reporting the master as readable at EOF.
                    if not chunk:
                        proc.wait(timeout=3)
                        break
                    output.extend(chunk)
                    if output.endswith(b"[y/N] "):
                        answer = next(replies, None)
                        self.assertIsNotNone(answer, output)
                        os.write(master, answer.encode() + b"\n")
                elif proc.poll() is not None:
                    break
        finally:
            os.close(master)
            os.close(slave)
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=3)
        return proc, output.decode()

    def test_targets_and_noninteractive_install(self):
        for system, arch, target in (("Linux", "x86_64", "linux-x86_64"),
                                     ("Linux", "aarch64", "linux-arm64"),
                                     ("Darwin", "x86_64", "macos-x86_64"),
                                     ("Darwin", "arm64", "macos-arm64")):
            self.fixture(target)
            self.assertIn("No terminal", self.install(OS=system, ARCH=arch))
            self.assertEqual(self.dest.read_bytes(), BINARY)
            self.assertFalse((self.local / "homesick").exists())
            self.dest.unlink()

    def test_bad_release(self):
        for bad in ("{}", "garbage", json.dumps([self.data]), json.dumps(dict(self.data, draft=True)),
                    json.dumps(dict(self.data, assets=self.data["assets"] * 2)),
                    json.dumps(dict(self.data, tag_name="v1.2.3/../next"))):
            self.release.write_text(bad)
            self.install(ok=False)
        self.fixture()
        self.install(ok=False, RATE="limited")
        self.install(ok=False, OS="Other")
        self.install(ok=False, ARCH="mips")
        self.assertFalse(self.dest.exists())

    def test_checksums_archive_and_version(self):
        self.sums.write_text(self.sums.read_text() * 2)
        self.install(ok=False)
        self.sums.write_text("0" * 64 + "  " + self.archive.name + "\n")
        self.install(ok=False)
        self.fixture(binary=b"", kind=tarfile.SYMTYPE)
        self.install(ok=False)
        self.fixture(binary=BINARY.replace(b"v1.2.3", b"v2.0.0"))
        self.install(ok=False)
        self.assertFalse(self.dest.exists())

    def test_signature_failures(self):
        self.data["assets"].pop()
        self.release.write_text(json.dumps(self.data))
        self.install(ok=False)
        self.fixture()
        self.bundle.unlink()
        self.install(ok=False)
        for field, value in (("identity", "https://github.com/other/repo"),
                             ("identity", "https://github.com/xentek/homezick/.github/workflows/ci.yml@refs/tags/v1.2.2"),
                             ("issuer", "https://other.example"), ("valid", False)):
            self.fixture()
            bundle = json.loads(self.bundle.read_text())
            bundle[field] = value
            self.bundle.write_text(json.dumps(bundle))
            self.assertIn("Signature verification failed", self.install(ok=False))
        self.fixture()
        self.sums.write_text(self.sums.read_text() + "\n")
        self.assertIn("Signature verification failed", self.install(ok=False))
        self.fixture()
        self.archive.write_bytes(b"damaged archive")
        self.assertIn("Checksum mismatch", self.install(ok=False))
        self.assertFalse(self.dest.exists())

    def test_reinstall_and_rollback(self):
        self.install()
        old = BINARY.replace(b"v1.2.3", b"v0.8.0")
        self.dest.write_bytes(old)
        self.install(ok=False)
        self.install("n\n", ok=False)
        self.install("y\n", ok=False, RATE="limited")
        self.install("y\n", ok=False, BROKEN="1")
        self.assertEqual(self.dest.read_bytes(), old)
        (self.tools / "mv").unlink()
        self.tool("mv", 'if [ "${2##*/}" = new ]; then kill -TERM "$PPID"; exit 1; fi\nexec /bin/mv "$@"')
        self.install("y\n", ok=False)
        self.assertEqual(self.dest.read_bytes(), old)
        (self.tools / "mv").unlink()
        (self.tools / "mv").symlink_to(shutil.which("mv"))
        self.install("y\nn\n")
        self.assertEqual(self.dest.read_bytes(), BINARY)

    def test_conflicts(self):
        self.local.mkdir(parents=True)
        self.dest.write_text("#!/bin/sh\necho unrelated > executed\n")
        self.dest.chmod(0o755)
        self.install("y\n", ok=False)
        self.assertFalse((self.root / "executed").exists())
        self.dest.unlink()
        self.dest.symlink_to(self.archive)
        self.install("y\n", ok=False)
        self.assertTrue(self.dest.is_symlink())
        self.dest.unlink()
        self.local.chmod(0o777)
        self.install(ok=False)
        self.assertFalse(self.dest.exists())

    def test_keep_old_zig_and_report_rbenv(self):
        self.local.mkdir(parents=True)
        old = self.local / "homesick"
        old.write_bytes(BINARY.replace(b"homezick", b"homesick"))
        old.chmod(0o755)
        shims = self.home / ".rbenv/shims"
        shims.mkdir(parents=True)
        (shims / "homesick").symlink_to(old)
        out = self.install(PATH=f"{shims}:{self.tools}:{self.local}")
        self.assertIn("rbenv shim", out)
        self.assertIn("earlier Zig Homesick", out)
        self.assertFalse(old.is_symlink())
        self.assertEqual(old.read_bytes(), BINARY.replace(b"homezick", b"homesick"))

    def test_gem_without_consent_and_missing_path(self):
        self.tool("gem", '''case "$1" in
list) echo true ;;
environment) echo /fixture ;;
uninstall) echo removed > removed ;;
esac''')
        out = self.install(PATH=str(self.tools))
        self.assertIn("Keeping the gem", out)
        self.assertIn('export PATH="$HOME/.local/bin:$PATH"', out)
        self.assertFalse((self.root / "removed").exists())
        self.assertFalse((self.home / ".profile").exists())

    def test_alternate_directory_and_shim(self):
        alt = self.home / "bin"
        alt.mkdir(mode=0o700)
        out = self.install("y\ny\n", PATH=f"{self.tools}:{alt}")
        self.assertIn("prefer the shim", out)
        self.assertTrue((alt / "homezick").is_file())
        shim = self.local / "homesick"
        self.assertTrue(shim.is_symlink())
        result = subprocess.run([shim, "a b", "c"], capture_output=True)
        self.assertEqual((result.returncode, result.stdout), (7, b"a b c\n"))

    def test_gem_path_order_and_independent_choices(self):
        self.tool("gem", '''case "$*" in
"list --local --exact --installed homesick") echo true ;;
"environment home") echo /fixture ;;
"uninstall homesick --install-dir /fixture --no-user-install") echo removed > removed ;;
*) exit 9 ;;
esac''')
        self.tool("rbenv", "exit 1")
        self.tool("homesick", "# Gem.bin_path('homesick')\nexit 1")
        out = self.install("y\nn\n")
        self.assertIn("gem uninstall homesick", out)
        self.assertIn("rbenv rehash", out)
        self.assertIn("prefer the shim", out)
        self.assertFalse((self.root / "removed").exists())
        out = self.install("y\nn\n", PATH=f"{self.local}:{self.tools}")
        self.assertIn(f"homesick resolves to {self.local}/homesick", out)
        self.assertNotIn("prefer the shim", out)
        (self.local / "homesick").unlink()
        self.install("y\nn\ny\n")
        self.assertTrue((self.root / "removed").exists())
        self.assertFalse((self.local / "homesick").exists())


if __name__ == "__main__":
    faulthandler.dump_traceback_later(90, exit=True)
    unittest.main(verbosity=2)
