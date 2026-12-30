"""Tests for the cowork-mem PostToolUse hook wiring (card gFeFnGRA). Synthetic data only.

The hook must run the script from the INSTALLED plugin (CLAUDE_PLUGIN_ROOT), never from a
hand-made symlink under the user's .claude skills folder, and a failure must leave one line in capture-errors.log.
Card mX4eAcvp: the hook is one direct python3 call, no `sh -c` wrapper; the script itself keeps the
store private, logs failures, rotates the log, stays silent and always exits 0.

Run: python3 -m unittest discover -s plugins/cowork-mem/skills/cowork-mem/tests
"""
import json
import os
import re
import shutil
import sqlite3
import subprocess
import tempfile
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parents[3]
HOOKS = PLUGIN / "hooks" / "hooks.json"
SYMLINK_PATH = re.compile(r"~/\.claude/skills|\$HOME/\.claude/skills|\.claude/skills/cowork-mem")


def hook_command():
    d = json.loads(HOOKS.read_text(encoding="utf-8"))
    return d["hooks"]["PostToolUse"][0]["hooks"][0]["command"]


def run_hook(home, plugin_root, payload, extra_env=None):
    """Run the hook exactly as the harness does: textual ${CLAUDE_PLUGIN_ROOT} substitution
    in the command string AND the env var exported, through a shell, payload on stdin
    (a str payload is sent as is)."""
    cmd = hook_command().replace("${CLAUDE_PLUGIN_ROOT}", str(plugin_root))
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "CLAUDE_PLUGIN_ROOT": str(plugin_root)}
    env.update(extra_env or {})
    data = payload if isinstance(payload, str) else json.dumps(payload)
    return subprocess.run(["sh", "-c", cmd], input=data, env=env,
                          capture_output=True, text=True, timeout=60)


def broken_plugin_copy(dest, missing_store=False):
    """A copy of the plugin whose memory_store.py exits 3 (or, with missing_store, is not
    there at all), so every capture write fails. (A plugin root that does not exist never
    reaches the script any more, so it cannot log anything: python3 itself reports the
    missing file.)"""
    root = Path(dest) / "broken-plugin"
    shutil.copytree(PLUGIN, root, ignore=shutil.ignore_patterns("tests", "__pycache__", "*.pyc"))
    store = root / "skills" / "cowork-mem" / "scripts" / "memory_store.py"
    if missing_store:
        store.unlink()
    else:
        store.write_text("import sys\nsys.stderr.write('synthetic store failure')\nsys.exit(3)\n",
                         encoding="utf-8")
    return root


def run_capture_with_main_raising(home, exc_expr):
    """Run post_tool_capture.run_hook() in a child python whose main() raises exc_expr
    (e.g. "KeyboardInterrupt()"), to reach the BaseException branch main() does not catch."""
    script = PLUGIN / "skills" / "cowork-mem" / "scripts" / "post_tool_capture.py"
    driver = ("import importlib.util, sys\n"
              "spec = importlib.util.spec_from_file_location('ptc', sys.argv[1])\n"
              "m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)\n"
              "def boom():\n    raise " + exc_expr + "\n"
              "m.main = boom\n"
              "m.run_hook()\n")
    env = {"PATH": os.environ["PATH"], "HOME": str(home)}
    return subprocess.run(["python3", "-c", driver, str(script)], input="", env=env,
                          capture_output=True, text=True, timeout=60)


OLD_SH_WRAPPER = ("sh -c 'umask 077; R=\"$1\"; D=\"$HOME/.claude/.cowork-mem\"; "
                  "COWORK_MEM_DB=\"$D/memory.db\" python3 \"$R/skills/cowork-mem/scripts/post_tool_capture.py\" "
                  "2>/dev/null || { rc=$?; }; exit 0' _ \"${CLAUDE_PLUGIN_ROOT}\"")
DIRECT = re.compile(r'python3 "\$\{CLAUDE_PLUGIN_ROOT\}/skills/cowork-mem/scripts/post_tool_capture\.py"')


def is_direct_python_call(cmd):
    """One python3 call on the plugin's script and nothing else: no shell, no other
    variable, no operator, no redirect, no substitution."""
    return bool(DIRECT.fullmatch(cmd)) and not re.search(r"sh -c|[;|&<>`]|\$\(", cmd)


EDIT = {"tool_name": "Edit", "tool_input": {"file_path": "/tmp/synthetic.txt", "old_string": "a", "new_string": "b"},
        "tool_response": "ok"}


# built from parts so a repo-wide grep for the old path finds no hit in this file either
USER_SKILLS = "~/.claude/" + "skills"
HOME_SKILLS = "$HOME/.claude/" + "skills"


class HookPluginRoot(unittest.TestCase):
    def test_no_skills_symlink_path_anywhere_in_plugin(self):
        # known positive first: the matcher must catch the shipped-before string
        self.assertTrue(SYMLINK_PATH.search("python3 " + USER_SKILLS + "/cowork-mem/scripts/x.py"))
        hits = []
        for p in PLUGIN.rglob("*"):
            if p.is_file() and "tests" not in p.parts and p.suffix in {".json", ".md", ".py", ".sh", ""}:
                for n, line in enumerate(p.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
                    if USER_SKILLS in line or HOME_SKILLS in line:
                        hits.append(f"{p.relative_to(PLUGIN)}:{n}")
        self.assertEqual(hits, [], hits)

    def test_hook_uses_plugin_root(self):
        self.assertIn("${CLAUDE_PLUGIN_ROOT}", hook_command())

    def test_hook_is_one_direct_python3_call(self):
        # known positive first: the shipped-before wrapper must fail the check
        self.assertFalse(is_direct_python_call(OLD_SH_WRAPPER))
        self.assertFalse(is_direct_python_call(hook_command() + " 2>/dev/null"))
        self.assertFalse(is_direct_python_call(hook_command() + " || true"))
        self.assertTrue(is_direct_python_call(hook_command()), hook_command())

    def test_fresh_home_without_symlink_captures_one_row(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertFalse((Path(home) / ".claude" / "skills").exists())
            r = run_hook(home, PLUGIN, EDIT)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual((r.stdout, r.stderr), ("", ""), "the hook must print nothing")
            db = Path(home) / ".claude" / ".cowork-mem" / "memory.db"
            self.assertTrue(db.exists(), "hook did not create the DB under the fresh HOME")
            con = sqlite3.connect(db)
            try:
                n = con.execute("select count(*) from observations").fetchone()[0]
            finally:
                con.close()
            self.assertEqual(n, 1)
            self.assertFalse((Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log").exists())

    def test_failing_store_is_non_blocking_and_logs_one_line(self):
        with tempfile.TemporaryDirectory() as home:
            r = run_hook(home, broken_plugin_copy(home), EDIT)
            self.assertEqual(r.returncode, 0, "hook must stay non-blocking")
            self.assertEqual((r.stdout, r.stderr), ("", ""), "a failure goes to the log, not to the harness")
            log = Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log"
            self.assertTrue(log.exists(), "a failed write must leave a log line")
            lines = [l for l in log.read_text().splitlines() if l.strip()]
            self.assertEqual(len(lines), 1, lines)
            self.assertIn("WRITE FAILED", lines[0])
            self.assertIn("memory_store add exited 3", lines[0])

    def test_crash_in_capture_is_non_blocking_and_logs_only_the_type(self):
        with tempfile.TemporaryDirectory() as home:
            r = run_hook(home, PLUGIN, "{not json synthetic-payload-text")
            self.assertEqual(r.returncode, 0, "hook must stay non-blocking")
            self.assertEqual((r.stdout, r.stderr), ("", ""))
            log = Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log"
            lines = [l for l in log.read_text().splitlines() if l.strip()]
            self.assertEqual(len(lines), 1, lines)
            # the line is a timestamp and the fixed type-only text, nothing after it
            self.assertRegex(lines[0], r"^\S+ \[cowork-mem\] HOOK FAILED: JSONDecodeError in post_tool_capture\.py$")
            self.assertNotIn("synthetic-payload-text", lines[0], "the payload must never reach the log")

    def test_missing_memory_store_is_non_blocking_and_logged(self):
        with tempfile.TemporaryDirectory() as home:
            r = run_hook(home, broken_plugin_copy(home, missing_store=True), EDIT)
            self.assertEqual(r.returncode, 0, "hook must stay non-blocking")
            self.assertEqual((r.stdout, r.stderr), ("", ""))
            log = Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log"
            self.assertTrue(log.exists(), "a missing memory_store.py must leave a log line")
            lines = [l for l in log.read_text().splitlines() if l.strip()]
            self.assertEqual(len(lines), 1, lines)
            self.assertRegex(lines[0], r"^\S+ \[cowork-mem\] WRITE FAILED: memory_store\.py not found "
                                       r"next to post_tool_capture\.py$")

    def test_keyboard_interrupt_and_nonzero_exit_are_logged_and_exit_0(self):
        for exc, name in (("KeyboardInterrupt()", "KeyboardInterrupt"), ("SystemExit(5)", "SystemExit")):
            with self.subTest(exc=exc), tempfile.TemporaryDirectory() as home:
                r = run_capture_with_main_raising(home, exc)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(r.stdout, "")
                log = Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log"
                lines = [l for l in log.read_text().splitlines() if l.strip()]
                self.assertEqual(len(lines), 1, lines)
                self.assertRegex(lines[0], r"^\S+ \[cowork-mem\] HOOK FAILED: " + name + r" in post_tool_capture\.py$")

    def test_clean_system_exit_is_not_logged(self):
        for exc in ("SystemExit(0)", "SystemExit(None)"):
            with self.subTest(exc=exc), tempfile.TemporaryDirectory() as home:
                r = run_capture_with_main_raising(home, exc)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertFalse((Path(home) / ".claude" / ".cowork-mem" / "capture-errors.log").exists())

    def test_inherited_cowork_mem_db_is_overridden(self):
        # the old wrapper always set COWORK_MEM_DB to the store under ~/.claude; so does the script
        with tempfile.TemporaryDirectory() as home:
            elsewhere = Path(home) / "elsewhere" / "memory.db"
            r = run_hook(home, PLUGIN, EDIT, {"COWORK_MEM_DB": str(elsewhere)})
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue((Path(home) / ".claude" / ".cowork-mem" / "memory.db").exists())
            self.assertFalse(elsewhere.exists())


if __name__ == "__main__":
    unittest.main()
