#!/usr/bin/env python3
"""
Negative control for check-directory-package.py.

Builds throwaway plugin trees. An enforced plugin with a file outside the
allow-list, or an allowed file that begins with #!, must exit 1. The same
extra file in report-only mode must exit 0. Another plugin's extra files must
not fail the default (token-efficiency-audit only) run, and must fail under
--enforce-all.

Run: python3 scripts/check-directory-package.test.py
"""

import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "check-directory-package.py")
REPO = os.path.dirname(HERE)
failures = []


def run(root, *args):
    return subprocess.run([sys.executable, SCRIPT, "--root", root, *args], capture_output=True, text=True)


def write(root, rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)


def clean_plugin(root, name="token-efficiency-audit"):
    base = f"plugins/{name}"
    write(root, f"{base}/.claude-plugin/plugin.json", "{}\n")
    write(root, f"{base}/.claude-plugin/icon.png", "not-really-png")
    write(root, f"{base}/README.md", "# readme\n")
    write(root, f"{base}/LICENSE", "MIT\n")
    write(root, f"{base}/skills/demo/SKILL.md", "---\nname: demo\n---\n")
    write(root, f"{base}/skills/demo/references/notes.md", "# notes\n")


def check(label, root, args, expect_rc, match=None):
    r = run(root, *args)
    out = r.stdout + r.stderr
    if r.returncode != expect_rc:
        failures.append(f"{label}: expected rc={expect_rc}, got {r.returncode}: {out.strip()}")
    elif match and match not in out:
        failures.append(f"{label}: output did not mention {match!r}: {out.strip()}")
    else:
        print(f"  ok  {label}")


print("negative controls - these MUST red:")
with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d)
    write(d, "plugins/token-efficiency-audit/.claude-plugin/config.json", "{}\n")
    write(d, "plugins/token-efficiency-audit/CONNECTORS.md", "# c\n")
    write(d, "plugins/token-efficiency-audit/MAINTAINERS.md", "# m\n")
    check("config.json, CONNECTORS.md and MAINTAINERS.md fail the enforced plugin",
          d, [], 1, match="config.json")

with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d)
    write(d, "plugins/token-efficiency-audit/skills/demo/SKILL.md", "#!/usr/bin/env python3\n")
    check("shebang inside an otherwise allowed markdown file fails",
          d, [], 1, match="#!")

with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d)
    write(d, "plugins/token-efficiency-audit/package.json", "{}\n")
    check("package.json fails", d, [], 1, match="package.json")

with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d, "other-plugin")
    write(d, "plugins/other-plugin/MAINTAINERS.md", "# m\n")
    check("--enforce-all fails a different plugin", d, ["--enforce-all"], 1, match="other-plugin")

print("known-positives - these MUST be green:")
with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d)
    write(d, "plugins/token-efficiency-audit/commands/audit.md", "# c\n")
    write(d, "plugins/token-efficiency-audit/agents/helper.md", "# a\n")
    check("allow-list files, including commands and agents markdown, pass", d, [], 0)

with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d)
    write(d, "plugins/token-efficiency-audit/CONNECTORS.md", "# c\n")
    check("report-only does not fail the enforced plugin", d, ["--report-only"], 0, match="report-only")

with tempfile.TemporaryDirectory(prefix="dirpkg-") as d:
    clean_plugin(d, "other-plugin")
    write(d, "plugins/other-plugin/scripts/run.py", "print(1)\n")
    write(d, "plugins/other-plugin/MAINTAINERS.md", "# m\n")
    check("default mode does not fail other plugins", d, [], 0, match="report-only")

check("this repo's token-efficiency-audit package is inside the allow-list", REPO, [], 0,
      match="token-efficiency-audit: directory package")

if failures:
    print(f"\n{len(failures)} failure(s):")
    for item in failures:
        print(f"  - {item}")
    sys.exit(1)
print("\nall directory-package cases behaved as declared")
