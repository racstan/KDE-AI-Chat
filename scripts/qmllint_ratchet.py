#!/usr/bin/env python3
"""qmllint ratchet: warning counts per QML file may only go down.

The widget has hundreds of existing qmllint warnings, so failing on any
warning would block every change. Instead each file's count is recorded in
scripts/qmllint_baseline.json; CI fails if a file gets more warnings than
its baseline, or if a new file has any. Lower counts are reported so the
baseline can be tightened with --update.

Usage:
  scripts/qmllint_ratchet.py [--qmllint PATH] [--update] [--strict]

The baseline records the qmllint version it was made with ("_qmllint_version").
On a different version the counts are not comparable, so increases are only a
warning (exit 0) unless --strict is given.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PACKAGE = os.path.join(ROOT, "org.kde.plasma.kdeaichat", "contents")
BASELINE = os.path.join(ROOT, "scripts", "qmllint_baseline.json")


def find_qmllint(explicit):
    candidates = [explicit] if explicit else [
        "qmllint6", "/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint", "qmllint",
    ]
    for candidate in candidates:
        path = shutil.which(candidate) or (candidate if os.access(candidate, os.X_OK) else None)
        if path:
            return path
    sys.exit("qmllint (Qt 6) not found")


def qml_files():
    for directory, _dirs, files in os.walk(PACKAGE):
        for name in sorted(files):
            if name.endswith(".qml"):
                yield os.path.relpath(os.path.join(directory, name), ROOT)


def count_warnings(qmllint, path):
    result = subprocess.run(
        [qmllint, path], capture_output=True, text=True, cwd=ROOT, timeout=300,
    )
    output = result.stdout + result.stderr
    return sum(1 for line in output.splitlines() if line.startswith(("Warning:", "Error:")))


def qmllint_version(qmllint):
    try:
        out = subprocess.run([qmllint, "--version"], capture_output=True, text=True, timeout=60)
        return (out.stdout + out.stderr).strip().splitlines()[0]
    except (OSError, subprocess.SubprocessError, IndexError):
        return "unknown"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--qmllint")
    parser.add_argument("--update", action="store_true", help="rewrite the baseline")
    parser.add_argument("--strict", action="store_true", help="fail on increases even if the qmllint version differs from the baseline's")
    args = parser.parse_args()

    qmllint = find_qmllint(args.qmllint)
    counts = {path: count_warnings(qmllint, path) for path in qml_files()}

    version = qmllint_version(qmllint)
    if args.update:
        counts["_qmllint_version"] = version
        with open(BASELINE, "w", encoding="utf-8") as f:
            json.dump(counts, f, indent=2, sort_keys=True)
            f.write("\n")
        print(f"Baseline written: {sum(v for v in counts.values() if isinstance(v, int))} warnings in {len(counts) - 1} files ({version})")
        return 0

    with open(BASELINE, encoding="utf-8") as f:
        baseline = json.load(f)
    base_version = baseline.pop("_qmllint_version", None)
    mismatch = base_version is not None and base_version != version
    if mismatch:
        print(f"Note: baseline was recorded with `{base_version}`, this host has `{version}`; "
              "counts may differ" + ("." if args.strict else ", so increases are only warnings (use --strict to fail)."))

    worse, better = [], []
    for path, count in sorted(counts.items()):
        allowed = baseline.get(path, 0)
        if count > allowed:
            worse.append(f"  {path}: {count} warnings (baseline {allowed})")
        elif count < allowed:
            better.append(f"  {path}: {count} warnings (baseline {allowed})")

    if better:
        print("Fewer warnings than baseline (run with --update to lock in):")
        print("\n".join(better))
    if worse:
        print("More qmllint warnings than baseline" + (" (warning only: version mismatch):" if mismatch and not args.strict else ":"))
        print("\n".join(worse))
        print(f"Run `{qmllint} <file>` to see them.")
        return 0 if mismatch and not args.strict else 1
    print(f"qmllint ratchet OK: {sum(counts.values())} warnings in {len(counts)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
