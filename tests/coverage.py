"""Combine unit and CLI kcov reports by source file and line."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
TARGET = 70


def read_report(path):
    lines = set()
    covered = set()
    report = ET.parse(path)
    # kcov uses absolute filenames for one file and source-relative paths for several.
    base = Path(report.findtext("sources/source") or ROOT)
    for source in report.iter("class"):
        file = (base / source.attrib["filename"]).resolve().relative_to(ROOT)
        if file.parts[0] != "src" or file.suffix != ".zig":
            continue
        for line in source.findall("lines/line"):
            key = (file, int(line.attrib["number"]))
            lines.add(key)
            if int(line.attrib["hits"]) > 0:
                covered.add(key)
    if not lines or not covered:
        sys.exit(f"No application coverage measured in {path}")
    return lines, covered


def measure(unit, binary, tag):
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run([
            "kcov", f"--include-path={ROOT}/src",
            "--exclude-region=LCOV_EXCL_START:LCOV_EXCL_STOP", tmp, unit,
        ], check=True)
        subprocess.run(["sh", "tests/smoke.sh", binary, tag], check=True,
                       env={**os.environ, "KCOV_DIR": tmp})
        tests, cli = [read_report(Path(tmp) / Path(exe).name / "cobertura.xml")
                      for exe in (unit, binary)]
        return tests[0] | cli[0], tests[1] | cli[1]


def report(lines, covered):
    rate = 100 * len(covered) / len(lines)
    summary = f"Line coverage: {len(covered)}/{len(lines)} ({rate:.2f}%, target {TARGET}%)"
    missing = sorted(lines - covered)
    detail = "\n".join(f"- `{file}:{line}`" for file, line in missing) or "None"
    text = f"## {summary}\n\nUncovered lines\n\n{detail}\n"
    print(text)
    if path := os.getenv("GITHUB_STEP_SUMMARY"):
        with open(path, "a") as output:
            output.write(text)
    if rate < TARGET:
        print(f"::warning::{summary}")


if __name__ == "__main__":
    os.chdir(ROOT)
    report(*measure(*sys.argv[1:]))
