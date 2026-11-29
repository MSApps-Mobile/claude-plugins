#!/usr/bin/env python3
"""
Trello qn7w3OsR - workflow-command injection through release-script output.

release.yml runs bump-version.sh and package-plugin.sh in steps that hold a
write token. Their ::error:: and status lines printed the checkout path, the
plugin.json version, the bump type and the output path as raw text. GitHub
reads every output line that starts with "::" as a workflow command, so a
value carrying a newline could start a line of its own, such as
"::set-output name=...::" or "::error::...".

Each case below runs a script with a value that carries
"\\n::set-output name=pwned::1\\n::error::injected" and asserts that the only
workflow-command line in the output is the one the script meant to print.

Run: python3 scripts/gha-escape.test.py
Exit 0 = every case behaved as declared.
"""

import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(HERE, "fixtures", "marketplace-versions", "agrees")

PAYLOAD = "x\n::set-output name=pwned::1\n::error::injected\r::warning::cr-injected"

failures = []


def command_lines(text):
    """Every line GitHub could read as a workflow command (leading blanks ignored)."""
    return [ln.lstrip() for ln in text.splitlines() if ln.lstrip().startswith("::")]


def check(label, argv, cwd, want_rc_zero, expected_prefixes, extra_env=None):
    # The ceiling is the temp root: GIT_CEILING_DIRECTORIES is colon-separated
    # and the payload carries "::", so a payload path cannot be the ceiling.
    env = dict(os.environ, GIT_CEILING_DIRECTORIES=tmp)
    env.pop("GITHUB_OUTPUT", None)
    if extra_env:
        env.update(extra_env)
    r = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True)
    out = r.stdout + "\n" + r.stderr
    cmds = command_lines(out)
    unexpected = [c for c in cmds if not any(c.startswith(p) for p in expected_prefixes)]
    if (r.returncode == 0) != want_rc_zero:
        failures.append(f"{label}: rc={r.returncode}, wanted {'0' if want_rc_zero else 'non-zero'}; output={out[-400:]!r}")
    elif unexpected:
        failures.append(f"{label}: injected workflow-command line(s) {unexpected!r}")
    elif len(cmds) != len(expected_prefixes):
        failures.append(f"{label}: expected {len(expected_prefixes)} command line(s) {expected_prefixes!r}, got {cmds!r}")
    else:
        print(f"  ok  {label}")


def tree(base, label):
    """A copy of the agrees fixture plus the scripts, rooted at base/label."""
    work = os.path.join(base, label)
    os.makedirs(os.path.dirname(work), exist_ok=True)
    shutil.copytree(FIX, work)
    shutil.copytree(HERE, os.path.join(work, "scripts"), ignore=shutil.ignore_patterns("fixtures", "__pycache__"))
    with open(os.path.join(work, "plugins", "alpha", "README.md"), "w") as f:
        f.write("alpha\n")
    return work


def set_version(work, version):
    pj = os.path.join(work, "plugins", "alpha", ".claude-plugin", "plugin.json")
    with open(pj, "w") as f:
        f.write('{"name": "alpha", "version": %s}\n' % __import__("json").dumps(version))


print("the shared helper escapes the way the GitHub toolkit escapes command data:")
helper = os.path.join(HERE, "gha-escape.sh")
if not os.path.isfile(helper):
    failures.append("scripts/gha-escape.sh is missing")
else:
    r = subprocess.run(
        ["bash", "-c", 'source "$1"; gha_escape "$2"', "_", helper, "a%b\r\nc\n%0A"],
        capture_output=True, text=True,
    )
    if r.stdout != "a%25b%0D%0Ac%0A%250A":
        failures.append(f"gha_escape: got {r.stdout!r}")
    else:
        print("  ok  % -> %25, CR -> %0D, LF -> %0A")

tmp = tempfile.mkdtemp(prefix="gha-escape-")
try:
    # A checkout directory whose name carries the payload.
    evil_base = os.path.join(tmp, "evil-root", PAYLOAD)

    print("bump-version.sh:")
    work = tree(evil_base, "missing-plugin-json")
    os.remove(os.path.join(work, "plugins", "alpha", ".claude-plugin", "plugin.json"))
    check("plugin.json not found, checkout path carries the payload",
          ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, False, ["::error::plugin.json not found"])

    work = tree(evil_base, "bad-version-path")
    set_version(work, "1.0")
    check("version not x.y.z, checkout path carries the payload",
          ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, False, ["::error::version in "])

    work = tree(tmp, "bad-version-value")
    set_version(work, "1.0" + PAYLOAD)
    check("version not x.y.z, the plugin.json version carries the payload",
          ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, False, ["::error::version in "])

    work = tree(tmp, "bad-bump-type")
    check("invalid bump type carries the payload",
          ["bash", "scripts/bump-version.sh", "alpha", "patch" + PAYLOAD], work, False, ["::error::Invalid bump type"])

    print("package-plugin.sh:")
    work = tree(evil_base, "missing-plugin-dir")
    shutil.rmtree(os.path.join(work, "plugins", "alpha"))
    check("plugin directory not found, checkout path carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, ["::error::Plugin directory not found"])

    work = tree(evil_base, "missing-claude-plugin")
    shutil.rmtree(os.path.join(work, "plugins", "alpha", ".claude-plugin"))
    check("missing .claude-plugin/, checkout path carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, ["::error::Missing .claude-plugin/"])

    work = tree(evil_base, "missing-plugin-json-pkg")
    os.remove(os.path.join(work, "plugins", "alpha", ".claude-plugin", "plugin.json"))
    check("missing plugin.json, checkout path carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, ["::error::Missing plugin.json"])

    work = tree(tmp, "pkg-output-dir")
    check("packaged, the output directory carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist" + PAYLOAD], work, True, [])

    work = tree(tmp, "pkg-one-file")
    os.remove(os.path.join(work, "plugins", "alpha", "README.md"))
    check("empty package refused, the output directory carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist" + PAYLOAD], work, False, ["::error::Packaged zip "])

    print("known-positive - a clean tree still bumps and packages:")
    work = tree(tmp, "clean")
    check("bump-version.sh alpha patch", ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, True, [])
    check("package-plugin.sh alpha dist", ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, True, [])
finally:
    shutil.rmtree(tmp, ignore_errors=True)

if failures:
    print("\nFAILED:")
    for f in failures:
        print("  - " + f)
    sys.exit(1)
print("\nall cases behaved as declared")
