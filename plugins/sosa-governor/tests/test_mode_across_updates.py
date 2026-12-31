"""The chosen mode survives an update, and the user sees the mode.

Claude Code installs each version of a plugin in its own folder and keeps one
data folder for all of them. So an update is played here as a second copy of
the plugin, with a higher version, next to the first and with the same data
folder. The real hook scripts run in both.
"""

import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest

PLUGIN = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEND = {"tool_name": "mcp__whatsapp__send_message", "tool_input": {}, "session_id": "fixture"}
CALM = ("CHANGED", "WARNING")


class ModeAcrossUpdates(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="sosa-governor-update-")
        self.data = os.path.join(self.tmp, "data", "sosa-governor-market")
        self.old = self.install("0.2.1")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def install(self, version):
        root = os.path.join(self.tmp, "cache", version)
        shutil.copytree(PLUGIN, root, ignore=shutil.ignore_patterns("audit", "tests"))
        path = os.path.join(root, ".claude-plugin", "plugin.json")
        with open(path) as f:
            manifest = json.load(f)
        manifest["version"] = version
        with open(path, "w") as f:
            json.dump(manifest, f, indent=2)
        return root

    def run_hook(self, root, script, payload, **env):
        full = dict(os.environ, CLAUDE_PLUGIN_ROOT=root, CLAUDE_PLUGIN_DATA=self.data)
        full.update(env)
        return subprocess.run([shutil.which("bash"), os.path.join(root, "hooks", "scripts", script)],
                              input=json.dumps(payload), capture_output=True, text=True, env=full, timeout=30)

    def start(self, root, **env):
        """What the user sees, and what Claude is told, at session start."""
        res = self.run_hook(root, "session-start.sh", {}, **env)
        self.assertEqual((res.returncode, res.stderr), (0, ""))
        out = json.loads(res.stdout)
        self.assertEqual(out["hookSpecificOutput"]["hookEventName"], "SessionStart")
        return out["systemMessage"], out["hookSpecificOutput"]["additionalContext"]

    def send(self, root, **env):
        return self.run_hook(root, "classify-and-gate.sh", SEND, **env).returncode

    def choose(self, text):
        os.makedirs(self.data, exist_ok=True)
        with open(os.path.join(self.data, "mode.json"), "w") as f:
            f.write(text)

    def set_in_plugin_folder(self, root, mode):
        with open(os.path.join(root, "config", "mode.json"), "w") as f:
            json.dump({"mode": mode}, f)

    # --- 1. The choice survives ---

    def test_an_update_keeps_enforce(self):
        self.choose('{"mode": "enforce"}')
        self.start(self.old)
        self.assertEqual(self.send(self.old), 2)
        new = self.install("0.2.2")
        self.assertEqual(self.send(new), 2)
        self.run_hook(new, "audit-post-tool.sh", SEND)
        audit = os.path.join(new, "audit")
        with open(os.path.join(audit, os.listdir(audit)[0])) as f:
            self.assertEqual([json.loads(line)["mode"] for line in f], ["enforce", "enforce"])
        user, claude = self.start(new)
        self.assertIn("enforce mode. High-impact MCP calls are blocked", user)
        self.assertIn("mode: enforce", claude)
        self.assertIn("The mode is still enforce", user)
        self.assertNotIn("MODE CHANGED", user)

    def test_known_negative_enforce_in_the_plugin_folder_is_lost(self):
        # Proves the update above is a real one: a choice made in the old
        # version's folder does not come along.
        self.set_in_plugin_folder(self.old, "enforce")
        self.assertEqual(self.send(self.old), 2)
        self.assertEqual(self.send(self.install("0.2.2")), 0)

    def test_report_only_only_when_nothing_was_chosen_or_when_chosen(self):
        self.assertEqual(self.send(self.old), 0)
        self.choose('{"mode": "report-only"}')
        self.set_in_plugin_folder(self.old, "enforce")
        self.assertEqual(self.send(self.old), 0)

    def test_enforce_holds_without_jq_and_without_the_mode_script(self):
        self.choose('{"mode": "enforce"}')
        bare = os.path.join(self.tmp, "bin")
        os.makedirs(bare)
        for tool in ("bash", "cat", "date", "dirname", "mkdir", "mv", "head"):
            os.symlink(shutil.which(tool), os.path.join(bare, tool))
        self.assertEqual(self.send(self.old, PATH=bare), 2)
        self.assertIn("enforce mode", self.start(self.old, PATH=bare)[0])
        lib = os.path.join(self.old, "hooks", "scripts", "lib", "mode.sh")
        for broken in ("empty", "missing"):
            with self.subTest(mode_sh=broken):
                open(lib, "w").close() if broken == "empty" else os.remove(lib)
                self.assertEqual(self.send(self.old), 2)
                res = self.run_hook(self.old, "session-start.sh", {})
                self.assertIn("missing or damaged", json.loads(res.stdout)["systemMessage"])

    def test_no_data_folder_falls_back_to_the_shipped_default_and_says_so(self):
        self.assertEqual(self.send(self.old, CLAUDE_PLUGIN_DATA=""), 0)
        self.assertIn("no data folder", self.start(self.old, CLAUDE_PLUGIN_DATA="")[0])
        self.set_in_plugin_folder(self.old, "enforce")
        self.assertEqual(self.send(self.old, CLAUDE_PLUGIN_DATA=""), 2)

    # --- 2. The user sees it ---

    def test_the_user_sees_the_mode_at_every_start(self):
        for mode, said in (("report-only", "logged, not blocked"), ("enforce", "are blocked")):
            self.choose(json.dumps({"mode": mode}))
            self.start(self.old)
            for _ in range(2):
                with self.subTest(mode=mode):
                    user = self.start(self.old)[0]
                    self.assertIn("SOSA Governor: %s mode" % mode, user)
                    self.assertIn(said, user)
                    for word in CALM:
                        self.assertNotIn(word, user)

    def test_the_user_sees_that_an_update_changed_the_mode(self):
        self.set_in_plugin_folder(self.old, "enforce")
        user = self.start(self.old)[0]
        self.assertIn("which an update replaces", user)
        self.assertIn(os.path.join(self.data, "mode.json"), user)
        new = self.install("0.2.2")
        user = self.start(new)[0]
        self.assertIn("MODE CHANGED from enforce to report-only", user)
        self.assertIn("from version 0.2.1 to 0.2.2", user)
        self.assertIn("were not carried over", user)
        # Said once, then the plain line again.
        self.assertNotIn("CHANGED", self.start(new)[0])

    def test_the_user_sees_a_change_without_an_update(self):
        self.choose('{"mode": "enforce"}')
        self.start(self.old)
        self.choose('{"mode": "report-only"}')
        user = self.start(self.old)[0]
        self.assertIn("MODE CHANGED from enforce to report-only", user)
        self.assertNotIn("version", user)

    def test_first_session_after_0_1_says_what_changed_and_how_to_block(self):
        user = self.start(self.old)[0]
        self.assertIn("Versions before 0.2.0 blocked these calls", user)
        self.assertIn('{"mode": "enforce"} in ' + os.path.join(self.data, "mode.json"), user)
        # The message's own instruction works.
        self.choose(re.search(r'put (\{.*?\}) in', user).group(1))
        self.assertEqual(self.send(self.old), 2)

    def test_a_choice_that_cannot_be_read_is_shown(self):
        for text in ('{"mode": "Enforce"}', "{not json", "", '{"other": 1}', json.dumps({"mode": 'a"b'})):
            with self.subTest(mode_json=text):
                self.choose(text)
                user = self.start(self.old)[0]
                self.assertIn("WARNING", user)
                self.assertIn(os.path.join(self.data, "mode.json"), user)
                self.assertEqual(self.send(self.old), 0)

    @unittest.skipIf(os.geteuid() == 0, "root ignores directory permissions")
    def test_a_data_folder_that_cannot_be_written_is_shown(self):
        os.makedirs(self.data)
        os.chmod(self.data, 0o555)
        try:
            self.assertIn("could not be saved", self.start(self.old)[0])
        finally:
            os.chmod(self.data, 0o755)

    def test_odd_characters_in_a_path_keep_the_json_valid(self):
        self.data = os.path.join(self.tmp, 'da"ta\\n\tx\né')
        user = self.start(self.old)[0]
        self.assertIn('da"ta\\n x\né', user)

    def test_a_windows_path_keeps_the_json_valid(self):
        # \\U, \\s and \\x are not JSON escapes, and \\n and \\t are the wrong ones.
        path = "C:\\Users\\new\\temp\\x\\sosa"
        self.assertIn("The mode is set in: " + path, self.start_with_mode_file(path))

    def start_with_mode_file(self, path):
        """Claude's half of the message, with the mode file's path replaced."""
        lib = os.path.join(self.old, "hooks", "scripts", "lib", "mode.sh")
        with open(lib, "a") as f:
            f.write("\nsosa_mode_file() { printf '%s' '" + path + "'; }\n")
        return self.start(self.old)[1]

    def test_control_characters_never_reach_the_screen(self):
        self.data = os.path.join(self.tmp, "da\x1b[2Jta\x07")
        res = self.run_hook(self.old, "session-start.sh", {})
        self.assertNotIn("\x1b", json.loads(res.stdout)["systemMessage"])
        self.choose(json.dumps({"mode": "\x1b[2J\nWiped"}))
        user, claude = self.start(self.old)
        for text in (user, claude):
            self.assertNotIn("\x1b", text)
            self.assertNotIn("\nWiped", text)

    @unittest.skipIf(os.geteuid() == 0, "root ignores directory permissions")
    def test_a_data_folder_that_cannot_be_opened_is_shown(self):
        self.choose('{"mode": "enforce"}')
        os.chmod(self.data, 0o000)
        try:
            user, claude = self.start(self.old)
            for text in (user, claude):
                self.assertIn("A mode chosen there may exist and was not read", text)
            # Not the words for a user who never chose.
            for wrong in ("Versions before 0.2.0", "To block them, put", "CHANGED"):
                self.assertNotIn(wrong, user)
        finally:
            os.chmod(self.data, 0o755)

    def test_the_skill_does_not_rely_on_a_bash_variable(self):
        with open(os.path.join(PLUGIN, "skills", "sosa-governor", "SKILL.md")) as f:
            text = " ".join(f.read().split())
        self.assertIn("It is not a variable in Bash commands, so write the full path.", text)

    def test_the_readme_says_it(self):
        with open(os.path.join(PLUGIN, "README.md")) as f:
            text = f.read()
        for said in ("The mode you choose survives updates. Other edits do not.",
                     "You see the mode at every session start,", "The data folder's file wins."):
            self.assertIn(said, text)


if __name__ == "__main__":
    unittest.main()
