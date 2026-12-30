#!/usr/bin/env python3
"""
Regression test for the SEC1 hardcoded-secrets scan in sosa-eval.sh.

SEC1 searches every file under an item and counts a hit when git tracks it:
  - a secret committed under node_modules/ is still flagged;
  - an untracked local node_modules/ (an `npm install`) does not change any score;
  - a grep that fails (status 2 or more) never awards the 2 points (fail closed).

Run: python3 scripts/sosa-eval-secrets-scan.test.py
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
# Built at runtime so no source line here matches the repo's secret scan.
SECRET = 'const api_' + 'key = "not-a-real-key-0123456789";\n'


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def sec(item):
    return int(item["secured"].split("/")[0])


class SecretsScan(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="sosa-eval-sec1-")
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

    def test_untracked_node_modules_secret_does_not_change_score(self):
        before = self.evaluate()
        self.assertNotIn("SEC: HARDCODED SECRETS DETECTED", before["issues"])
        write(os.path.join(self.plugin, "node_modules", "pkg", "config.js"), SECRET)
        self.assertEqual(before, self.evaluate())

    def test_committed_node_modules_secret_is_flagged(self):
        before = self.evaluate()
        write(os.path.join(self.plugin, "node_modules", "pkg", "config.js"), SECRET)
        self.commit()
        after = self.evaluate()
        self.assertIn("SEC: HARDCODED SECRETS DETECTED", after["issues"])
        self.assertEqual(sec(after), sec(before) - 2)

    def test_committed_secret_outside_node_modules_is_flagged(self):
        before = self.evaluate()
        write(os.path.join(self.plugin, "src", "config.js"), SECRET)
        self.commit()
        after = self.evaluate()
        self.assertIn("SEC: HARDCODED SECRETS DETECTED", after["issues"])
        self.assertEqual(sec(after), sec(before) - 2)

    def test_failing_grep_awards_no_points(self):
        before = self.evaluate()
        shim = os.path.join(self.root, "shim")
        os.makedirs(shim)
        fake = os.path.join(shim, "grep")
        write(fake, "#!/bin/sh\nexit 2\n")
        os.chmod(fake, os.stat(fake).st_mode | stat.S_IEXEC)
        env = dict(os.environ, PATH=shim + os.pathsep + os.environ["PATH"])
        after = self.evaluate(env=env)
        self.assertIn("SEC: secrets scan did not complete (grep status 2)", after["issues"])
        self.assertLessEqual(sec(after), sec(before) - 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
