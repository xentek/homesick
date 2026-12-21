"""Disabled Ruby commands must ignore their arguments and castle files."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

binary = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as temp:
    home = Path(temp).resolve()
    marker = home / "invoked"
    probe = home / "private-command"
    probe.write_text('#!/bin/sh\n: > "$HOME/invoked"\n')
    probe.chmod(0o700)
    env = dict(os.environ, HOME=str(home), SHELL=str(probe), PATH=str(home))
    hooks = []
    for store in (".homezick", ".homesick"):
        castle = home / store / "repos" / ("work" if store == ".homezick" else "legacy")
        (castle / "home").mkdir(parents=True)
        hook = castle / ".homesickrc"
        hook.write_text('File.write(File.join(ENV.fetch("HOME"), "invoked"), "private-hook")\n')
        hooks.append(hook)

    def run(*args):
        return subprocess.run([binary, *args], cwd=home, env=env, capture_output=True,
                              stdin=subprocess.DEVNULL, timeout=5)

    for name, args in (("exec", ["work", str(probe)]), ("exec_all", [str(probe)]),
                       ("rc", ["work"]), ("rc", ["legacy"])):
        help_page = run("help", name)
        assert help_page.returncode == 0 and not help_page.stderr
        assert name.encode() in help_page.stdout and b"private" not in help_page.stdout
        for flags in ([], ["--force"], ["--dry-run"], ["-f", "-d"]):
            result = run(name, *args, *flags)
            assert result.returncode == 2 and not result.stdout
            assert result.stderr == help_page.stdout
            assert not marker.exists()

    # A reader opening the hook would block without a writer and hit the timeout.
    rc_help = run("help", "rc").stdout
    for hook in hooks:
        hook.unlink()
        os.mkfifo(hook)
        for flags in ([], ["--force"], ["--dry-run"]):
            result = run(*flags, "rc", hook.parent.name, "private-argument")
            assert result.returncode == 2 and not result.stdout
            assert result.stderr == rc_help
            assert not marker.exists()
