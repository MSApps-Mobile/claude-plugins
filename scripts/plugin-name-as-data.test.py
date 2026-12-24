#!/usr/bin/env python3
"""
Trello 7uYEVnlQ - the plugin directory name is data, never Python source.

A plugin name is a folder name from merged repo content, and release.yml runs
under `contents: write`. package-plugin.sh read the version with
    python3 -c "...open('$CLAUDE_PLUGIN_DIR/plugin.json')..."
and release.yml's "Generate release notes" step read the description with
    python3 -c "...open('plugins/$PLUGIN/.claude-plugin/plugin.json')..."
so a crafted folder name (or a quote in the checkout path) ran as code.
bump-version.sh was fixed the same way by card tIL3cCkK (#104); its test is in
marketplace-versions.test.py.

Every case below must leave no PWNED file. package-plugin.sh must either refuse
the name (non-zero, no package) or package normally; the release-notes step
must still write the plugin's own description into the notes.

Run: python3 scripts/plugin-name-as-data.test.py
Exit 0 = every case behaved as declared.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
RELEASE_YML = os.path.join(REPO, ".github", "workflows", "release.yml")

DESCRIPTION = "Alpha test plugin description"

PAYLOADS = [
    # the card's literal example: close the open('...') call and run code
    "a'];import os;os.system('touch PWNED');#",
    # breaks out of a single-quoted open('...')
    "a'+str(__import__('os').system('touch PWNED'))+'",
    # breaks out of a double-quoted string
    'a"+str(__import__("os").system("touch PWNED"))+"',
]

failures = []
env = {k: os.environ[k] for k in ("PATH", "HOME", "LANG", "TMPDIR") if k in os.environ}
env.update({"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"})


def release_notes_body():
    """The run: body of release.yml's "Generate release notes" step, as the runner sees it.

    Read as text (no YAML library on every runner): the block scalar after
    `run: |` up to the first line indented less than its first line.
    """
    lines = open(RELEASE_YML).read().split("\n")
    start = next(i for i, l in enumerate(lines) if l.strip() == "- name: Generate release notes")
    run = next(i for i in range(start, len(lines)) if lines[i].strip() == "run: |")
    body = []
    indent = None
    for l in lines[run + 1:]:
        if l.strip() == "":
            body.append("")
            continue
        n = len(l) - len(l.lstrip(" "))
        if indent is None:
            indent = n
        if n < indent:
            break
        body.append(l[indent:])
    return "\n".join(body) + "\n"


def make_tree(root, plugin):
    """A minimal repo at `root` holding one plugin in folder `plugin`, plus this repo's scripts."""
    pdir = os.path.join(root, "plugins", plugin, ".claude-plugin")
    os.makedirs(pdir)
    json.dump({"name": "alpha", "version": "1.0.0", "description": DESCRIPTION}, open(os.path.join(pdir, "plugin.json"), "w"))
    os.makedirs(os.path.join(root, "plugins", plugin, "skills", "alpha"))
    open(os.path.join(root, "plugins", plugin, "skills", "alpha", "SKILL.md"), "w").write("---\nname: alpha\ndescription: x\n---\n")
    shutil.copytree(HERE, os.path.join(root, "scripts"), ignore=shutil.ignore_patterns("fixtures", "__pycache__"))
    subprocess.run(["git", "init", "-q", root], env=env, check=True)
    git = ["git", "-C", root, "-c", "user.name=t", "-c", "user.email=t@t"]
    subprocess.run(git + ["add", "-A"], env=env, check=True)
    subprocess.run(git + ["commit", "-q", "-m", "init"], env=env, check=True)


def pwned_in(*dirs):
    return [os.path.join(d, "PWNED") for d in dirs if os.path.exists(os.path.join(d, "PWNED"))]


def package_case(label, root, plugin):
    out = os.path.join(root, "dist")
    r = subprocess.run(["bash", "scripts/package-plugin.sh", plugin, out], cwd=root, env=env, capture_output=True, text=True)
    pwned = pwned_in(root, os.path.join(root, "scripts"), os.path.join(root, "plugins", plugin))
    made = os.path.isdir(out) and os.listdir(out)
    refused = r.returncode != 0 and not made
    packaged = r.returncode == 0 and made == ["alpha-1.0.0.plugin"] if plugin == "alpha" else r.returncode == 0 and bool(made)
    if pwned or not (refused or packaged):
        failures.append(f"package-plugin.sh {label}: rc={r.returncode} made={made} pwned={pwned} err={r.stderr[-300:]!r}")
    else:
        print(f"  ok  package-plugin.sh {label}: {'refused' if refused else 'packaged normally'}, nothing executed")


def notes_case(label, root, plugin):
    notes = os.path.join(root, "release_notes.md")
    body = release_notes_body().replace("/tmp/release_notes.md", notes)
    gh_out = os.path.join(root, "gh_output")
    e = dict(env, PLUGIN=plugin, NEW_VERSION="1.0.1", OLD_VERSION="1.0.0", GITHUB_OUTPUT=gh_out)
    # GitHub runs a run: body as `bash --noprofile --norc -eo pipefail {0}`.
    r = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", body], cwd=root, env=e, capture_output=True, text=True)
    pwned = pwned_in(root, os.path.join(root, "scripts"), os.path.join(root, "plugins", plugin))
    text = open(notes).read() if os.path.exists(notes) else ""
    if pwned or r.returncode != 0 or DESCRIPTION not in text:
        failures.append(f"release.yml notes step {label}: rc={r.returncode} pwned={pwned} description_in_notes={DESCRIPTION in text} err={r.stderr[-300:]!r}")
    else:
        print(f"  ok  release.yml notes step {label}: description read as data, nothing executed")


tmp = tempfile.mkdtemp()
try:
    # Positive control: a plain name packages and its notes carry the description.
    root = os.path.join(tmp, "plain")
    make_tree(root, "alpha")
    package_case("plain name", root, "alpha")
    root = os.path.join(tmp, "plain-notes")
    make_tree(root, "alpha")
    notes_case("plain name", root, "alpha")

    # Crafted plugin folder names.
    for i, plugin in enumerate(PAYLOADS):
        root = os.path.join(tmp, f"evil-name-{i}")
        make_tree(root, plugin)
        package_case(f"crafted plugin name #{i + 1}", root, plugin)
        # a fresh tree, so a PWNED left by the package case is not counted twice
        root = os.path.join(tmp, f"evil-notes-{i}")
        make_tree(root, plugin)
        notes_case(f"crafted plugin name #{i + 1}", root, plugin)

    # The plugin.json path package-plugin.sh builds also carries the checkout
    # path (REPO_ROOT), which a name allow-list does not cover: a quote in the
    # checkout directory must not reach Python source either. The name is a
    # valid one, so this must package normally.
    for i, payload in enumerate(PAYLOADS[1:]):
        root = os.path.join(tmp, f"evil-root-{i}", payload)
        os.makedirs(os.path.dirname(root))
        make_tree(root, "alpha")
        package_case(f"crafted checkout path #{i + 1}", root, "alpha")
finally:
    shutil.rmtree(tmp, ignore_errors=True)

if failures:
    print("\nFAILED:")
    for f in failures:
        print("  - " + f)
    sys.exit(1)
print("\nall cases behaved as declared")
