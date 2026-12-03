#!/usr/bin/env python3
"""
Claude plugin-directory file allow-list.

Unverified organizations may publish Markdown, .txt, .json, .yaml/.yml, and
images. The directory also refuses a file that begins with ``#!`` and
package-manager manifests. Plugins that passed review contain only:

  .claude-plugin/plugin.json
  .claude-plugin/icon.<image> or icon.<image> at the plugin root
  README.md
  LICENSE (or LICENSE.md / LICENSE.txt)
  skills/**/*.md
  commands/**/*.md
  agents/**/*.md

Default mode enforces that list for plugins/token-efficiency-audit/ and exits
1 if anything else is present (including a shebang in an otherwise allowed
file). Every other plugin is report-only: violations are printed as warnings
and do not fail the run, so this PR does not turn the rest of the catalogue
red.

  --enforce-all   fail on every plugin, not only the enforced set
  --report-only   never fail; print every violation
  --plugin NAME   enforce just that plugin (repeatable), ignore the default set

Exit 0 = the enforced set is clean, 1 = an enforced plugin is not, 2 = usage.
"""

import argparse
import os
import sys

IMAGE_EXT = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg"}
ROOT_FILES = {"README.md", "LICENSE", "LICENSE.md", "LICENSE.txt"}
SKILL_ROOTS = ("skills/", "commands/", "agents/")
# Enforced in CI. Other plugins stay report-only unless --enforce-all.
ENFORCE = {"token-efficiency-audit"}


def allowed(rel):
    """True when rel (plugin-relative, slash-separated) may ship."""
    if rel in ROOT_FILES or rel == ".claude-plugin/plugin.json":
        return True
    parts = rel.split("/")
    base = parts[-1]
    ext = os.path.splitext(base)[1].lower()
    if ext in IMAGE_EXT and base.startswith("icon.") and (
        len(parts) == 1 or (len(parts) == 2 and parts[0] == ".claude-plugin")
    ):
        return True
    if any(rel.startswith(root) for root in SKILL_ROOTS) and rel.endswith(".md") and len(parts) >= 2:
        return True
    return False


def shebang(path):
    try:
        with open(path, "rb") as fh:
            return fh.read(2) == b"#!"
    except OSError:
        return False


def plugin_problems(plugin_dir):
    problems = []
    for dirpath, dirnames, filenames in os.walk(plugin_dir):
        dirnames[:] = sorted(d for d in dirnames if d != ".git")
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, plugin_dir).replace(os.sep, "/")
            if not allowed(rel):
                problems.append(f"{rel}: not in the directory allow-list")
            elif shebang(full):
                problems.append(f"{rel}: file begins with #! (the directory refuses scripts)")
    return problems


def plugins(root):
    base = os.path.join(root, "plugins")
    if not os.path.isdir(base):
        return
    for name in sorted(os.listdir(base)):
        path = os.path.join(base, name)
        if os.path.isdir(path):
            yield name, path


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", default=".")
    ap.add_argument("--enforce-all", action="store_true",
                    help="fail if any plugin contains a file outside the allow-list")
    ap.add_argument("--report-only", action="store_true",
                    help="print violations for every plugin and exit 0")
    ap.add_argument("--plugin", action="append", default=[],
                    help="enforce this plugin only (repeatable)")
    args = ap.parse_args()
    if args.enforce_all and args.report_only:
        print("::error::--enforce-all and --report-only cannot be combined", file=sys.stderr)
        return 2

    named = set(args.plugin)
    failed = False
    saw = False
    for name, path in plugins(args.root):
        saw = True
        problems = plugin_problems(path)
        if args.report_only:
            enforced = False
        elif args.enforce_all or (named and name in named):
            enforced = True
        elif not named and name in ENFORCE:
            enforced = True
        else:
            enforced = False
        if not problems:
            if enforced:
                print(f"✓ {name}: directory package is within the allow-list")
            continue
        if enforced:
            failed = True
            for item in problems:
                print(f"::error file=plugins/{name}/{item.split(':', 1)[0]}::{name}: {item}")
        else:
            print(f"::warning::{name}: report-only, {len(problems)} file(s) outside the directory allow-list")
    if named:
        missing = named - {name for name, _ in plugins(args.root)}
        for name in sorted(missing):
            print(f"::error::plugin directory not found: {name}")
            failed = True
    if not saw:
        print("::error::no plugins/ directory")
        return 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
