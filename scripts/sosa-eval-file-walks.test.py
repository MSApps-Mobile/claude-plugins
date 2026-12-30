#!/usr/bin/env python3
"""
Regression test for the file walks in sosa-eval.sh (SEC2 and O2).

The walks read the files git tracks under an item, not a directory walk that
prunes by name:
  - a .env committed under node_modules/ is still found by SEC2;
  - an untracked local node_modules/ (an `npm install`) does not change any score;
  - when the file listing fails, SEC1, SEC2 and O2 award nothing (fail
    closed), including when only an append to the listing fails;
  - a committed .env symlink with a missing target is still flagged.

Run: python3 scripts/sosa-eval-file-walks.test.py
"""

import json
import os
import shutil
import stat
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "sosa-eval.sh")
GIT = ["git", "-c", "user.name=test", "-c", "user.email=test@example.invalid",
       "-c", "commit.gpgsign=false"]


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


class FileWalks(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="sosa-eval-walks-")
        self.plugin = os.path.join(self.root, "plugins", "demo")
        write(os.path.join(self.plugin, "SKILL.md"),
              "---\nname: demo\ndescription: role and purpose\n---\n"
              "# Role\nImpact level: low. Ask user to confirm. Escalate on error.\n")
        write(os.path.join(self.plugin, "README.md"), "demo\n")
        write(os.path.join(self.plugin, ".claude-plugin", "plugin.json"), '{"name": "demo"}\n')
        subprocess.run(["git", "init", "-q", self.root], check=True)
        self.commit()

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def commit(self):
        subprocess.run(GIT + ["-C", self.root, "add", "-A"], check=True)
        subprocess.run(GIT + ["-C", self.root, "commit", "-q", "-m", "fixture"], check=True)

    def evaluate(self, env=None):
        out = subprocess.run(["bash", SCRIPT, self.root, "--json"], capture_output=True,
                             text=True, check=True, env=env)
        items = {i["name"]: i for i in json.loads(out.stdout)}
        return items["demo"]

    def test_untracked_node_modules_env_does_not_change_score(self):
        before = self.evaluate()
        write(os.path.join(self.plugin, "node_modules", "pkg", ".env"), "KEY=value\n")
        write(os.path.join(self.plugin, "node_modules", "pkg", "SKILL.md"), "word " * 3000)
        after = self.evaluate()
        self.assertEqual(before, after)

    def test_committed_node_modules_env_is_flagged(self):
        before = self.evaluate()
        self.assertNotIn(".env files committed", before["issues"])
        write(os.path.join(self.plugin, "node_modules", "pkg", ".env"), "KEY=value\n")
        self.commit()
        after = self.evaluate()
        self.assertIn("SEC: .env files committed", after["issues"])
        self.assertEqual(int(after["secured"].split("/")[0]),
                         int(before["secured"].split("/")[0]) - 1)

    def test_committed_long_skill_md_under_node_modules_is_not_lean(self):
        write(os.path.join(self.plugin, "node_modules", "pkg", "SKILL.md"), "word " * 3000)
        self.commit()
        self.assertIn("SKILL.md is 3000 words", "\n".join(self.evaluate()["issues"]))

    def test_failed_listing_awards_neither_sec2_nor_o2(self):
        before = self.evaluate()
        shim = os.path.join(self.root, "shim")
        os.makedirs(shim)
        fake = os.path.join(shim, "git")
        # rev-parse says "inside a work tree", every other git call fails.
        write(fake, '#!/bin/sh\nfor a in "$@"; do [ "$a" = rev-parse ] && { echo true; exit 0; }; done\nexit 128\n')
        os.chmod(fake, os.stat(fake).st_mode | stat.S_IEXEC)
        env = dict(os.environ, PATH=shim + os.pathsep + os.environ["PATH"])
        after = self.evaluate(env=env)
        self.assertIn("SEC: could not list files for the .env check", after["issues"])
        self.assertIn("O: could not list files to measure SKILL.md size", after["issues"])
        self.assertIn("SEC: secrets scan did not complete (file listing failed)", after["issues"])
        # SEC1 (2) and SEC2 (1) both fail closed.
        self.assertEqual(int(after["secured"].split("/")[0]),
                         int(before["secured"].split("/")[0]) - 3)
        self.assertEqual(int(after["orchestrated"].split("/")[0]),
                         int(before["orchestrated"].split("/")[0]) - 1)

    def test_failed_append_awards_neither_sec2_nor_o2(self):
        write(os.path.join(self.plugin, ".env"), "KEY=value\n")
        self.commit()
        before = self.evaluate()
        # An exported function replaces the printf builtin: the append of the
        # .env entry to the listing fails, every other printf works.
        shim = ('printf() { if [ "$1" = \'%s\\0\' ]; then case "$2" in *.env) return 1 ;; esac; fi; '
                'builtin printf "$@"; }; export -f printf; exec bash "$0" "$@"')
        out = subprocess.run(["bash", "-c", shim, SCRIPT, self.root, "--json"],
                             capture_output=True, text=True, check=True)
        after = {i["name"]: i for i in json.loads(out.stdout)}["demo"]
        self.assertIn("SEC: could not list files for the .env check", after["issues"])
        self.assertIn("O: could not list files to measure SKILL.md size", after["issues"])
        self.assertIn("SEC: secrets scan did not complete (file listing failed)", after["issues"])
        # SEC2 was already withheld for the .env; SEC1 fails closed (2) and O2
        # loses its point.
        self.assertEqual(int(after["secured"].split("/")[0]),
                         int(before["secured"].split("/")[0]) - 2)
        self.assertEqual(int(after["orchestrated"].split("/")[0]),
                         int(before["orchestrated"].split("/")[0]) - 1)

    def assert_dangling_env_flagged(self, commit):
        before = self.evaluate()
        self.assertNotIn(".env files committed", before["issues"])
        os.symlink("missing-target", os.path.join(self.plugin, ".env"))
        if commit:
            self.commit()
        after = self.evaluate()
        self.assertIn("SEC: .env files committed", after["issues"])
        self.assertEqual(int(after["secured"].split("/")[0]),
                         int(before["secured"].split("/")[0]) - 1)

    def test_committed_dangling_env_symlink_is_flagged(self):
        self.assert_dangling_env_flagged(commit=True)

    def test_dangling_env_symlink_outside_a_work_tree_is_flagged(self):
        shutil.rmtree(os.path.join(self.root, ".git"))
        self.assert_dangling_env_flagged(commit=False)


if __name__ == "__main__":
    unittest.main(verbosity=2)
