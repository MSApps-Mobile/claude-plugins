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

The second half covers $GITHUB_OUTPUT. The runner reads that file one
NAME=VALUE line at a time and decodes nothing, so a value carrying CR or LF
ends its line early and the rest is read as an output of its own. Escaping
cannot help there; the release scripts must refuse such a value. Those cases
assert a non-zero exit, an output file with no key in it, and an error line
that names the output but never prints the value. The same half checks that
zip, unzip and du error text (which can carry the checkout path) is printed
through gha_escape.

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

    # The output directory names plugin_file, so a payload in it is now refused
    # at the $GITHUB_OUTPUT write (it used to package and exit 0).
    work = tree(tmp, "pkg-output-dir")
    check("output directory carries the payload, refused at the output write",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist" + PAYLOAD], work, False,
          ["::error::refusing to write GitHub Actions output"])

    work = tree(tmp, "pkg-one-file")
    os.remove(os.path.join(work, "plugins", "alpha", "README.md"))
    check("empty package refused, the output directory carries the payload",
          ["bash", "scripts/package-plugin.sh", "alpha", "dist" + PAYLOAD], work, False, ["::error::Packaged zip "])

    print("known-positive - a clean tree still bumps and packages:")
    work = tree(tmp, "clean")
    check("bump-version.sh alpha patch", ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, True, [])
    check("package-plugin.sh alpha dist", ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, True, [])

    print("$GITHUB_OUTPUT - the shared helper refuses a CR or LF value:")
    INJECTED = "injected_key=1"
    out_dir = os.path.join(tmp, "gh-out")
    os.makedirs(out_dir)

    def run_helper(label, args, want_ok, want_file, want_error_names=None):
        gh_out = os.path.join(out_dir, label.replace(" ", "-"))
        env = dict(os.environ, GITHUB_OUTPUT=gh_out)
        r = subprocess.run(["bash", "-c", 'source "$1"; shift; gha_set_outputs "$@"', "_", helper] + args,
                           env=env, capture_output=True, text=True)
        got = open(gh_out).read() if os.path.exists(gh_out) else ""
        out = r.stdout + r.stderr
        cmds = command_lines(out)
        if (r.returncode == 0) != want_ok:
            failures.append(f"helper {label}: rc={r.returncode}, wanted {'0' if want_ok else 'non-zero'}; output={out!r}")
        elif got != want_file:
            failures.append(f"helper {label}: $GITHUB_OUTPUT holds {got!r}, wanted {want_file!r}")
        elif INJECTED in out:
            failures.append(f"helper {label}: the refused value was printed: {out!r}")
        elif want_error_names is not None and (len(cmds) != 1 or not cmds[0].startswith("::error::refusing to write GitHub Actions output")
                                               or any(n not in cmds[0] for n in want_error_names)):
            failures.append(f"helper {label}: wanted one refusal line naming {want_error_names!r}, got {cmds!r}")
        else:
            print(f"  ok  {label}")

    if not os.path.isfile(helper):
        failures.append("scripts/gha-escape.sh is missing")
    else:
        run_helper("plain values are written", ["a", "1", "b_c", "dist/alpha-1.0.0.plugin"], True,
                   "a=1\nb_c=dist/alpha-1.0.0.plugin\n")
        run_helper("LF in a value is refused, no key written", ["a", "1", "b", "x\n" + INJECTED], False, "", ["'b'"])
        run_helper("CR in a value is refused, no key written", ["a", "1", "b", "x\r" + INJECTED], False, "", ["'b'"])
        run_helper("CRLF in the first value is refused", ["a", "x\r\n" + INJECTED, "b", "2"], False, "", ["'a'"])
        run_helper("an output name with LF is refused", ["a\n" + INJECTED, "1"], False, "", [])
        run_helper("an output name with = is refused", ["a=b", "1"], False, "", [])
        run_helper("an odd argument count is refused", ["a"], False, "", [])

    def check_output(label, argv, cwd, want_ok, want_file, extra_env=None):
        """Run a release script with GITHUB_OUTPUT set; assert the exit, the file and the log."""
        gh_out = os.path.join(out_dir, label.replace(" ", "-").replace("/", "-"))
        env = dict(os.environ, GIT_CEILING_DIRECTORIES=tmp, GITHUB_OUTPUT=gh_out)
        if extra_env:
            env.update(extra_env)
        r = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True)
        got = open(gh_out).read() if os.path.exists(gh_out) else ""
        out = r.stdout + "\n" + r.stderr
        cmds = command_lines(out)
        raw = [ln for ln in out.replace("\r", "\n").splitlines() if ln.startswith(INJECTED)]
        if (r.returncode == 0) != want_ok:
            failures.append(f"{label}: rc={r.returncode}, wanted {'0' if want_ok else 'non-zero'}; output={out[-400:]!r}")
        elif got != want_file:
            failures.append(f"{label}: $GITHUB_OUTPUT holds {got!r}, wanted {want_file!r}")
        elif raw:
            failures.append(f"{label}: the value reached the log raw: {raw!r}")
        elif not want_ok and (len(cmds) != 1 or not cmds[0].startswith("::error::refusing to write GitHub Actions output")):
            failures.append(f"{label}: wanted one refusal line, got {cmds!r}")
        elif not want_ok and INJECTED in cmds[0]:
            failures.append(f"{label}: the refusal line prints the value: {cmds[0]!r}")
        else:
            print(f"  ok  {label}")

    print("$GITHUB_OUTPUT - package-plugin.sh refuses a CR or LF value and writes no key:")
    for name, sep in (("LF", "\n"), ("CR", "\r")):
        work = tree(tmp, "out-dir-" + name)
        check_output(f"{name} in the output directory",
                     ["bash", "scripts/package-plugin.sh", "alpha", "dist" + sep + INJECTED], work, False, "")
        work = tree(tmp, "out-version-" + name)
        set_version(work, "1.0.0" + sep + INJECTED)
        check_output(f"{name} in the plugin.json version",
                     ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, "")

    print("$GITHUB_OUTPUT - plain values still land:")
    work = tree(tmp, "out-clean")
    check_output("bump-version.sh writes new_version and old_version",
                 ["bash", "scripts/bump-version.sh", "alpha", "patch"], work, True,
                 "new_version=1.0.1\nold_version=1.0.0\n")
    check_output("package-plugin.sh writes plugin_file and plugin_version",
                 ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, True,
                 "plugin_file=dist/alpha-1.0.1.plugin\nplugin_version=1.0.1\n")

    # bump-version.sh holds both of its values to x.y.z before the write, so a
    # CR or LF cannot reach its output through any input. Hold every script
    # release.yml runs to the helper instead: none of them may touch
    # $GITHUB_OUTPUT itself.
    print("$GITHUB_OUTPUT - every script release.yml runs writes it only through the helper:")
    release_scripts = ["detect-changed-plugins.sh", "bump-version.sh", "check-plugin-name.sh",
                       "marketplace-versions.py", "package-plugin.sh"]
    for name in release_scripts:
        text = open(os.path.join(HERE, name)).read()
        if "GITHUB_OUTPUT" in text:
            failures.append(f"{name} names GITHUB_OUTPUT itself; write outputs with gha_set_outputs")
        else:
            print(f"  ok  {name} does not write GITHUB_OUTPUT itself")
    for name in ("bump-version.sh", "package-plugin.sh"):
        if "gha_set_outputs " not in open(os.path.join(HERE, name)).read():
            failures.append(f"{name} no longer writes its outputs through gha_set_outputs")
        else:
            print(f"  ok  {name} writes its outputs through gha_set_outputs")

    # zip, unzip and du print their own error text, which can carry the
    # checkout path. package-plugin.sh must pass it through gha_escape.
    print("package-plugin.sh - zip, unzip and du error text is escaped:")
    work = tree(evil_base, "zip-fails")
    ro = os.path.join(work, "dist")
    os.makedirs(ro)
    os.chmod(ro, 0o555)
    try:
        if os.access(ro, os.W_OK):
            print("  skip zip failure case: running as a user who can write a 0555 directory")
        else:
            check("zip cannot write, the checkout path carries the payload",
                  ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, ["::error::zip failed"])
    finally:
        os.chmod(ro, 0o755)

    for tool in ("unzip", "du"):
        work = tree(tmp, "fake-" + tool)
        shim = os.path.join(tmp, "shim-" + tool)
        os.makedirs(shim)
        with open(os.path.join(shim, tool), "w") as f:
            f.write("#!/bin/sh\nprintf '%s\\n' \"$FAKE_ERR\" >&2\nexit 1\n")
        os.chmod(os.path.join(shim, tool), 0o755)
        check(f"{tool} fails, its error text carries the payload",
              ["bash", "scripts/package-plugin.sh", "alpha", "dist"], work, False, [f"::error::{tool} failed"],
              extra_env={"PATH": shim + os.pathsep + os.environ["PATH"], "FAKE_ERR": tool + ": " + PAYLOAD})
finally:
    shutil.rmtree(tmp, ignore_errors=True)

if failures:
    print("\nFAILED:")
    for f in failures:
        print("  - " + f)
    sys.exit(1)
print("\nall cases behaved as declared")
