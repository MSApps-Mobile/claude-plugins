"""Tests for the sosa-governor hooks.

Report-only is the default (config/mode.json missing, or any value but exactly
"enforce"): the PreToolUse hook never exits 2, writes exactly one JSONL audit
line per call with `decision` set, and logs a call enforce would deny as
`would_deny`. The known-negative proves enforce still denies.

No computed score widens anything: a high-impact call is judged only by
config/impact-registry.json and config/mode.json, whatever
config/trust-state.json says. Tests T1-T8 below pin that.

Each test runs the REAL hook scripts from a temp copy of the plugin, so the
plugin's own config/ and audit/ are never written.
"""

import glob
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest

PLUGIN = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

UNLISTED_READ = {
    "tool_name": "mcp__example_server__read_item",
    "tool_input": {"id": "fixture"},
    "session_id": "fixture-session",
}
HIGH_IMPACT = {
    "tool_name": "mcp__whatsapp__send_message",
    "tool_input": {"recipient": "fixture", "message": "fixture"},
    "session_id": "fixture-session",
}
MEDIUM_IMPACT = {
    "tool_name": "mcp__387a2a7c-fixture__notion-update-page",
    "tool_input": {"page_id": "fixture"},
    "session_id": "fixture-session",
}
LOW_IMPACT = {
    "tool_name": "mcp__whatsapp__list_chats",
    "tool_input": {},
    "session_id": "fixture-session",
}

# The enforce deny message and the SessionStart banner.
WIDEN_BY_PERSON = (
    "To allow this tool, a person reclassifies it in config/impact-registry.json "
    "after reading audit/."
)
BANNER_SENTENCE = (
    "No score widens anything here: a person changes a tool's impact level in "
    "config/impact-registry.json after reading the audit log."
)
HOOKS = ("classify-and-gate.sh", "audit-post-tool.sh", "session-start.sh")
ABSENT = object()


@unittest.skipUnless(shutil.which("jq") and shutil.which("bash"), "needs bash and jq")
class SosaGovernorReportOnly(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="sosa-governor-test-")
        self.root = os.path.join(self.tmp, "sosa-governor")
        shutil.copytree(PLUGIN, self.root, ignore=shutil.ignore_patterns("audit", "tests"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def set_mode(self, mode):
        path = os.path.join(self.root, "config", "mode.json")
        if mode is None:
            os.remove(path)
            return
        with open(path, "w") as f:
            json.dump({"mode": mode}, f)

    def run_hook(self, script, payload):
        env = dict(os.environ, CLAUDE_PLUGIN_ROOT=self.root, CLAUDE_PLUGIN_DATA=os.path.join(self.tmp, "data"))
        res = subprocess.run(
            ["bash", os.path.join(self.root, "hooks", "scripts", script)],
            input=json.dumps(payload), capture_output=True, text=True, env=env, timeout=30,
        )
        if script == "session-start.sh":
            # Its stdout is one JSON object; the tests read Claude's half of it.
            res.stdout = json.loads(res.stdout)["hookSpecificOutput"]["additionalContext"]
        return res

    def audit_lines(self):
        lines = []
        for path in sorted(glob.glob(os.path.join(self.root, "audit", "*.jsonl"))):
            with open(path) as f:
                lines.extend(line for line in f.read().splitlines() if line.strip())
        return [json.loads(line) for line in lines]

    def state_path(self):
        return os.path.join(self.root, "config", "trust-state.json")

    def set_trust_state(self, state):
        """ABSENT deletes the file, a str is written raw, anything else as JSON."""
        path = self.state_path()
        if state is ABSENT:
            if os.path.exists(path):
                os.remove(path)
            return
        with open(path, "w") as f:
            f.write(state if isinstance(state, str) else json.dumps(state))

    def state_sha(self):
        with open(self.state_path(), "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()

    def fresh(self):
        self.tearDown()
        self.setUp()

    def test_shipped_mode_is_report_only(self):
        with open(os.path.join(PLUGIN, "config", "mode.json")) as f:
            self.assertEqual(json.load(f)["mode"], "report-only")

    def test_unlisted_read_exit0_one_jsonl_line_with_decision(self):
        res = self.run_hook("classify-and-gate.sh", UNLISTED_READ)
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = self.audit_lines()
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["tool"], UNLISTED_READ["tool_name"])
        self.assertTrue(lines[0]["decision"])
        self.assertEqual(lines[0]["mode"], "report-only")

    def test_high_impact_logged_would_deny_exit0(self):
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = self.audit_lines()
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0]["impact_level"], "high")
        self.assertEqual(lines[0]["decision"], "would_deny")

    def test_missing_or_unknown_mode_is_report_only(self):
        for mode in (None, "Enforce", "deny", ""):
            with self.subTest(mode=mode):
                self.tearDown()
                self.setUp()
                self.set_mode(mode)
                res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertEqual(self.audit_lines()[0]["decision"], "would_deny")

    def test_report_only_never_writes_trust_state(self):
        before = self.state_sha()
        self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        res = self.run_hook("audit-post-tool.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.state_sha(), before)

    def test_known_negative_enforce_still_denies(self):
        self.set_mode("enforce")
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 2)
        self.assertIn("HIGH-IMPACT action blocked", res.stderr)
        self.assertEqual(self.audit_lines()[0]["decision"], "denied")
        # A read is still allowed in enforce.
        self.assertEqual(self.run_hook("classify-and-gate.sh", UNLISTED_READ).returncode, 0)

    def write_mode_raw(self, text):
        with open(os.path.join(self.root, "config", "mode.json"), "w") as f:
            f.write(text)

    def modes_seen(self):
        """The mode each of the three hooks resolves from the same mode.json."""
        self.run_hook("classify-and-gate.sh", UNLISTED_READ)
        self.run_hook("audit-post-tool.sh", UNLISTED_READ)
        lines = self.audit_lines()
        pre = [l["mode"] for l in lines if "decision" in l]
        post = [l["mode"] for l in lines if "event" in l]
        start = self.run_hook("session-start.sh", {}).stdout
        start_mode = "enforce" if "mode: enforce" in start else (
            "report-only" if "mode: report-only" in start else None)
        return pre, post, start_mode

    def test_all_three_hooks_agree_on_the_mode(self):
        # One predicate (hooks/scripts/lib/mode.sh), so
        # PreToolUse, PostToolUse and SessionStart cannot drift apart.
        cases = {
            '{"mode": "enforce"}': "enforce",
            '{"mode": "report-only"}': "report-only",
            '{"mode": "Enforce"}': "report-only",
            '{"other": 1}': "report-only",
            "{not json": "report-only",
            "": "report-only",
            None: "report-only",
        }
        for raw, want in cases.items():
            with self.subTest(mode_json=raw):
                self.tearDown()
                self.setUp()
                if raw is None:
                    self.set_mode(None)
                else:
                    self.write_mode_raw(raw)
                pre, post, start_mode = self.modes_seen()
                self.assertEqual(pre, [want])
                self.assertEqual(post, [want])
                self.assertEqual(start_mode, want)

    def test_mode_predicate_has_one_copy(self):
        scripts = os.path.join(PLUGIN, "hooks", "scripts")
        for name in ("classify-and-gate.sh", "audit-post-tool.sh", "session-start.sh"):
            with self.subTest(hook=name):
                with open(os.path.join(scripts, name)) as f:
                    text = f.read()
                self.assertNotIn(".mode // empty", text)
                self.assertTrue(
                    'source "$(dirname "$0")/lib/mode.sh"' in text
                    or 'source "${0%/*}/lib/mode.sh"' in text
                    or 'source "$HOOK_DIR/lib/mode.sh"' in text, name)
                self.assertIn('MODE="$(sosa_mode "$MODE_FILE")"', text)

    def test_session_start_names_the_mode(self):
        self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        res = self.run_hook("session-start.sh", {})
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("mode: report-only", res.stdout)
        self.assertIn("1 would_deny", res.stdout)

    # --- No computed score widens anything (T1-T8) ---

    def test_t1_enforce_tool_at_or_above_old_threshold_is_denied(self):
        for score in (1.0, 5.0):
            with self.subTest(score=score):
                self.fresh()
                self.set_mode("enforce")
                self.set_trust_state({"trust_threshold": 1.0, "gain_on_approval": 0.1,
                                      "tools": {HIGH_IMPACT["tool_name"]: score}})
                res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                self.assertEqual(res.returncode, 2, res.stderr)
                decisions = [l["decision"] for l in self.audit_lines()]
                self.assertEqual(decisions, ["denied"])
                self.assertNotIn("allow_trusted", decisions)

    def test_t2_report_only_tool_at_old_threshold_is_would_deny(self):
        self.set_trust_state({"trust_threshold": 1.0,
                              "tools": {HIGH_IMPACT["tool_name"]: 1.0}})
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual([l["decision"] for l in self.audit_lines()], ["would_deny"])

    def test_t3_decision_is_independent_of_trust_state(self):
        tool = HIGH_IMPACT["tool_name"]
        with open(os.path.join(PLUGIN, "config", "trust-state.json")) as f:
            tombstone = f.read()
        states = {
            "absent": ABSENT,
            "empty-object": {},
            "tombstone": tombstone,
            "tool-at-1.0": {"trust_threshold": 1.0, "tools": {tool: 1.0}},
            "tool-at-99": {"trust_threshold": 1.0, "tools": {tool: 99}},
            "tool-at-minus-1": {"trust_threshold": 1.0, "tools": {tool: -1}},
            "tool-at-string": {"trust_threshold": 1.0, "tools": {tool: "x"}},
            "malformed-json": "{not json",
        }
        expected = {"enforce": (2, "denied"), "report-only": (0, "would_deny")}
        for mode, (want_rc, want_decision) in expected.items():
            # Baseline: an empty state file.
            self.fresh()
            self.set_mode(mode)
            self.set_trust_state({})
            base = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
            base_decisions = [l["decision"] for l in self.audit_lines()]
            self.assertEqual((base.returncode, base_decisions), (want_rc, [want_decision]))
            for name, state in states.items():
                with self.subTest(mode=mode, state=name):
                    self.fresh()
                    self.set_mode(mode)
                    self.set_trust_state(state)
                    res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                    self.assertEqual(res.returncode, base.returncode, res.stderr)
                    self.assertEqual([l["decision"] for l in self.audit_lines()],
                                     base_decisions)

    def test_t4_post_tool_use_never_writes_trust_state(self):
        legacy = {"trust_threshold": 1.0, "gain_on_approval": 0.1,
                  "tools": {HIGH_IMPACT["tool_name"]: 0.1}}
        for mode in ("enforce", "report-only"):
            for name, state in (("legacy", legacy), ("shipped", None)):
                with self.subTest(mode=mode, state=name):
                    self.fresh()
                    self.set_mode(mode)
                    if state is not None:
                        self.set_trust_state(state)
                    before = self.state_sha()
                    for _ in range(12):
                        res = self.run_hook("audit-post-tool.sh", HIGH_IMPACT)
                        self.assertEqual(res.returncode, 0, res.stderr)
                    self.assertEqual(self.state_sha(), before)
                    # The completed audit line is still written, once per call.
                    events = [l.get("event") for l in self.audit_lines()]
                    self.assertEqual(events, ["completed"] * 12)
            with self.subTest(mode=mode, state="absent"):
                self.fresh()
                self.set_mode(mode)
                self.set_trust_state(ABSENT)
                for _ in range(12):
                    self.assertEqual(self.run_hook("audit-post-tool.sh", HIGH_IMPACT).returncode, 0)
                self.assertFalse(os.path.exists(self.state_path()))

    def test_t5_enforce_deny_message_names_no_score(self):
        self.set_mode("enforce")
        self.set_trust_state({})
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 2)
        self.assertIn("HIGH-IMPACT action blocked", res.stderr)
        self.assertIn("Tool: " + HIGH_IMPACT["tool_name"], res.stderr)
        self.assertIn("Impact: high", res.stderr)
        self.assertIn("Reason: ", res.stderr)
        self.assertIn(WIDEN_BY_PERSON, res.stderr)
        self.assertNotIn("Trust score", res.stderr)
        self.assertNotIn("will increase", res.stderr)
        for payload, decision in ((LOW_IMPACT, "allow"), (MEDIUM_IMPACT, "allow_logged")):
            with self.subTest(tool=payload["tool_name"]):
                r = self.run_hook("classify-and-gate.sh", payload)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(self.audit_lines()[-1]["decision"], decision)

    def test_t6_hooks_carry_no_trust_score_code(self):
        scripts = os.path.join(PLUGIN, "hooks", "scripts")
        for name in HOOKS:
            with open(os.path.join(scripts, name)) as f:
                text = f.read()
            for needle in ("trust-state", "TRUST_STATE", "allow_trusted", "bc "):
                with self.subTest(hook=name, needle=needle):
                    self.assertNotIn(needle, text)

    def test_t7_banner_claims_no_trust_gradient(self):
        self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        res = self.run_hook("session-start.sh", {})
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertNotIn("Trust gradient is active", res.stdout)
        self.assertNotIn("earn autonomy", res.stdout)
        self.assertIn(BANNER_SENTENCE, res.stdout)
        self.assertIn("mode: report-only", res.stdout)
        self.assertIn("1 would_deny", res.stdout)

    def test_t8_shipped_trust_state_is_a_retired_tombstone(self):
        with open(os.path.join(PLUGIN, "config", "trust-state.json")) as f:
            state = json.load(f)
        self.assertEqual(state["status"], "RETIRED")
        for key in ("tools", "trust_threshold", "gain_on_approval", "decay_on_incident"):
            self.assertNotIn(key, state)


def _fake_path_without_jq(tmp):
    """A PATH dir holding the tools the hook needs, minus jq."""
    d = os.path.join(tmp, "nojq-bin")
    os.makedirs(d, exist_ok=True)
    for tool in ("bash", "cat", "head", "date", "mkdir", "dirname", "env", "bc", "mktemp", "mv", "rm"):
        real = shutil.which(tool)
        if real and not os.path.lexists(os.path.join(d, tool)):
            os.symlink(real, os.path.join(d, tool))
    return d


@unittest.skipUnless(shutil.which("jq") and shutil.which("bash"), "needs bash and jq")
class SosaGovernorFailsSafe(unittest.TestCase):
    """A hook run that ends without a decision must fail CLOSED in enforce (exit 2,
    the only code that blocks) and OPEN in report-only (exit 0). Exit 1 or 127
    does not block, so before 0.2.0 those runs let a call through.
    """

    setUp = SosaGovernorReportOnly.setUp
    set_mode = SosaGovernorReportOnly.set_mode
    run_hook = SosaGovernorReportOnly.run_hook

    def tearDown(self):
        audit = os.path.join(self.root, "audit")
        if os.path.isdir(audit):
            os.chmod(audit, 0o755)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_hook_env(self, script, payload, **extra):
        env = dict(os.environ, CLAUDE_PLUGIN_ROOT=self.root, CLAUDE_PLUGIN_DATA=os.path.join(self.tmp, "data"))
        env.update(extra)
        return subprocess.run(
            [shutil.which("bash"), os.path.join(self.root, "hooks", "scripts", script)],
            input=json.dumps(payload), capture_output=True, text=True, env=env, timeout=30,
        )

    def lock_audit(self):
        audit = os.path.join(self.root, "audit")
        os.makedirs(audit, exist_ok=True)
        os.chmod(audit, 0o555)

    def test_hooks_json_wraps_events_in_hooks_key(self):
        # Every official plugin hooks.json wraps its events in "hooks";
        # events at the top level are not read as hooks.
        with open(os.path.join(PLUGIN, "hooks", "hooks.json")) as f:
            data = json.load(f)
        self.assertIn("hooks", data)
        for event in ("SessionStart", "PreToolUse", "PostToolUse"):
            self.assertIn(event, data["hooks"])
            self.assertNotIn(event, data)

    @unittest.skipIf(os.geteuid() == 0, "root ignores directory permissions")
    def test_newly_loaded_hooks_log_and_block_nothing_by_default(self):
        # Run each command the way hooks.json declares it, in the shipped mode,
        # over every high-impact tool in the shipped registry.
        import re
        with open(os.path.join(self.root, "hooks", "hooks.json")) as f:
            hooks = json.load(f)["hooks"]
        with open(os.path.join(self.root, "config", "impact-registry.json")) as f:
            tools = [e["pattern"] for e in json.load(f)["tools"]["high"]]
        self.assertGreater(len(tools), 5)
        env = dict(os.environ, CLAUDE_PLUGIN_ROOT=self.root, CLAUDE_PLUGIN_DATA=os.path.join(self.tmp, "data"))

        def fire(event, payload):
            ran = 0
            for group in hooks[event]:
                if group["matcher"] and not re.fullmatch(group["matcher"], payload.get("tool_name", "")):
                    continue
                for hook in group["hooks"]:
                    res = subprocess.run(["/bin/sh", "-c", hook["command"]], input=json.dumps(payload),
                                         capture_output=True, text=True, env=env, timeout=30)
                    self.assertEqual((res.returncode, res.stderr), (0, ""), hook["command"])
                    self.assertNotIn('"decision"', res.stdout)
                    ran += 1
            self.assertEqual(ran, 1, event)

        fire("SessionStart", {"session_id": "t"})
        for tool in tools:
            payload = {"tool_name": tool, "tool_input": {}, "session_id": "t"}
            fire("PreToolUse", payload)
            fire("PostToolUse", payload)
        lines = SosaGovernorReportOnly.audit_lines(self)
        self.assertEqual([l["tool"] for l in lines if l.get("decision") == "would_deny"], tools)
        self.assertEqual([l["tool"] for l in lines if l.get("event") == "completed"], tools)
        self.assertEqual(len(lines), 2 * len(tools))

    def test_enforce_unwritable_audit_denies(self):
        # The "denied" log write failed under set -e and exited 1 (allow).
        self.set_mode("enforce")
        self.lock_audit()
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 2, res.stderr)

    @unittest.skipIf(os.geteuid() == 0, "root ignores directory permissions")
    def test_report_only_unwritable_audit_allows(self):
        self.lock_audit()
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_enforce_without_jq_denies(self):
        # jq missing -> exit 127 (allow), and mode.sh read enforce as report-only.
        self.set_mode("enforce")
        res = self.run_hook_env("classify-and-gate.sh", HIGH_IMPACT, PATH=_fake_path_without_jq(self.tmp))
        self.assertEqual(res.returncode, 2, res.stderr)

    def test_report_only_without_jq_allows(self):
        res = self.run_hook_env("classify-and-gate.sh", HIGH_IMPACT, PATH=_fake_path_without_jq(self.tmp))
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_report_only_missing_registry_allows(self):
        # jq exit 2 under set -e became the hook's exit 2, so report-only blocked.
        os.remove(os.path.join(self.root, "config", "impact-registry.json"))
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_enforce_missing_registry_denies(self):
        self.set_mode("enforce")
        os.remove(os.path.join(self.root, "config", "impact-registry.json"))
        res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 2, res.stderr)

    def test_hook_exits_only_0_or_2(self):
        for mode in ("enforce", "report-only"):
            for payload in (HIGH_IMPACT, UNLISTED_READ):
                with self.subTest(mode=mode, tool=payload["tool_name"]):
                    self.set_mode(mode)
                    res = self.run_hook_env("classify-and-gate.sh", payload, PATH=_fake_path_without_jq(self.tmp))
                    self.assertIn(res.returncode, (0, 2), res.stderr)

    # ── jq problems, large input, signals ──

    def _path_with_failing_jq(self):
        d = _fake_path_without_jq(self.tmp)
        stub = os.path.join(d, "jq")
        if not os.path.lexists(stub):
            with open(stub, "w") as f:
                f.write("#!/bin/sh\nexit 1\n")
            os.chmod(stub, 0o755)
        return d

    def test_enforce_with_failing_jq_denies(self):
        # jq on PATH but failing read the mode as report-only (exit 0).
        self.set_mode("enforce")
        res = self.run_hook_env("classify-and-gate.sh", HIGH_IMPACT, PATH=self._path_with_failing_jq())
        self.assertEqual(res.returncode, 2, res.stderr)

    def test_large_tool_input_logs_one_line(self):
        # `jq -c | head -c 500` died with SIGPIPE (141) under pipefail.
        big = {"tool_name": "mcp__whatsapp__list_chats", "session_id": "t",
               "tool_input": {"q": "A" * 300000}}
        for mode in ("report-only", "enforce"):
            with self.subTest(mode=mode):
                self.tearDown()
                self.setUp()
                self.set_mode(mode)
                res = self.run_hook("classify-and-gate.sh", big)
                self.assertEqual(res.returncode, 0, res.stderr)
                lines = SosaGovernorReportOnly.audit_lines(self)
                self.assertEqual(len(lines), 1)

    def test_large_high_impact_input_is_denied_and_logged(self):
        # Before 0.2.0 the hook ended with 141 here: not blocked, no audit
        # line. It was a race, seen in 4 of 100 runs at 20,000 characters and in
        # every run at 200,000, so one pass proves nothing: each size runs 10 times.
        # The deny text shows the hook decided; the EXIT trap prints another.
        for mode, want, decision in (("enforce", 2, "denied"), ("report-only", 0, "would_deny")):
            for size in (20000, 30000, 64000, 200000):
                with self.subTest(mode=mode, size=size):
                    self.tearDown()
                    self.setUp()
                    self.set_mode(mode)
                    big = dict(HIGH_IMPACT, tool_input={"message": "A" * size})
                    for _ in range(10):
                        res = self.run_hook("classify-and-gate.sh", big)
                        self.assertEqual(res.returncode, want, res.stderr)
                        self.assertNotIn("before a decision", res.stderr)
                        self.assertEqual("HIGH-IMPACT action blocked" in res.stderr, mode == "enforce")
                    lines = SosaGovernorReportOnly.audit_lines(self)
                    self.assertEqual([l["decision"] for l in lines], [decision] * 10)

    def _killed(self, mode):
        import signal
        import time
        self.set_mode(mode)
        env = dict(os.environ, CLAUDE_PLUGIN_ROOT=self.root, CLAUDE_PLUGIN_DATA=os.path.join(self.tmp, "data"))
        proc = subprocess.Popen(
            [shutil.which("bash"), os.path.join(self.root, "hooks", "scripts", "classify-and-gate.sh")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        time.sleep(0.5)  # the hook is waiting on stdin
        proc.send_signal(signal.SIGTERM)
        time.sleep(0.2)
        proc.stdin.close()
        proc.wait(timeout=10)
        proc.stdout.close()
        proc.stderr.close()
        return proc.returncode

    def test_sigterm_fails_closed_in_enforce(self):
        # A hook killed by SIGTERM exited 143, which lets the call run.
        self.assertEqual(self._killed("enforce"), 2)

    def test_sigterm_fails_open_in_report_only(self):
        self.assertEqual(self._killed("report-only"), 0)

    @unittest.skipIf(os.geteuid() == 0, "root ignores directory permissions")
    def test_post_tool_unwritable_audit_exits_0_with_warning(self):
        # audit-post-tool.sh exited 1 with the line lost and no word why.
        self.lock_audit()
        res = self.run_hook("audit-post-tool.sh", HIGH_IMPACT)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("SOSA Governor", res.stderr)

    def test_hook_commands_quote_plugin_root(self):
        # `claude plugin validate` warns ${CLAUDE_PLUGIN_ROOT} is unquoted.
        with open(os.path.join(PLUGIN, "hooks", "hooks.json")) as f:
            data = json.load(f)
        for event, groups in data["hooks"].items():
            for g in groups:
                for h in g["hooks"]:
                    with self.subTest(event=event):
                        self.assertIn('"${CLAUDE_PLUGIN_ROOT}/', h["command"])

    # ── Runs that end before a decision ──

    def _each_mode(self):
        """Yield (mode, wanted exit) with a fresh plugin copy for each mode."""
        for mode, want in (("enforce", 2), ("report-only", 0)):
            self.tearDown()
            self.setUp()
            self.set_mode(mode)
            yield mode, want

    def _write_config(self, name, data):
        with open(os.path.join(self.root, "config", name), "w") as f:
            json.dump(data, f)

    def test_malformed_high_pattern_fails_closed(self):
        # classify_tool swallowed jq's error (`2>/dev/null | head -1`
        # inside $(...)), so a bad tools.high pattern dropped later high tools
        # to medium and enforce allowed them.
        registry = {
            "default_level": "medium",
            "tools": {
                "high": [{"pattern": "(", "reason": "malformed"},
                         {"pattern": "^mcp__whatsapp__send_message$", "reason": "send"}],
                "medium": [{"pattern": "^mcp__whatsapp__", "reason": "whatsapp"}],
                "low": [],
            },
        }
        for mode, want in self._each_mode():
            with self.subTest(mode=mode):
                self._write_config("impact-registry.json", registry)
                res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                self.assertEqual(res.returncode, want, res.stderr)
                self.assertIn("before a decision", res.stderr)

    def test_empty_or_missing_tool_name_goes_to_the_trap(self):
        # The non-MCP branch decided "allow" for an empty or missing
        # tool_name. Only a non-empty, non-mcp__ name is a built-in tool.
        payloads = {
            "missing": {"tool_input": {}, "session_id": "t"},
            "empty": {"tool_name": "", "tool_input": {}, "session_id": "t"},
            "null": {"tool_name": None, "tool_input": {}, "session_id": "t"},
            "not-a-string": {"tool_name": {"x": 1}, "tool_input": {}, "session_id": "t"},
        }
        for mode, want in self._each_mode():
            for label, payload in payloads.items():
                with self.subTest(mode=mode, tool_name=label):
                    res = self.run_hook("classify-and-gate.sh", payload)
                    self.assertEqual(res.returncode, want, res.stderr)
        # A real built-in tool is still let through in enforce.
        self.set_mode("enforce")
        builtin = {"tool_name": "Read", "tool_input": {}, "session_id": "t"}
        self.assertEqual(self.run_hook("classify-and-gate.sh", builtin).returncode, 0)

    # ── Private data, unusable registry ──

    MARKER = "canary-marker-value"

    def _assert_no_secret(self, res):
        self.assertNotIn(self.MARKER, res.stdout + res.stderr)
        for folder, _, names in os.walk(self.root):
            for name in names:
                with open(os.path.join(folder, name), "rb") as f:
                    self.assertNotIn(self.MARKER.encode(), f.read(), name)

    def _secret_payloads(self):
        s = self.MARKER
        inputs = {
            "short": {"password": s},
            "nested": {"a": [{"b": {"c": [1, s]}}]},
            "field name": {s: 1},
            "plain text input": s,
            "very large": {"first": s, "fill": "A" * 200000, "last": s},
        }
        for label, value in inputs.items():
            yield label, {"tool_name": HIGH_IMPACT["tool_name"], "session_id": "t",
                          "tool_input": value, "tool_response": value}

    def test_no_input_value_reaches_the_log(self):
        # The hook wrote the first 500 characters of tool_input as input_summary.
        fields = {"classify-and-gate.sh": {"timestamp", "session_id", "tool", "impact_level",
                                           "reason", "decision", "mode"},
                  "audit-post-tool.sh": {"timestamp", "session_id", "tool", "impact_level",
                                         "event", "mode"}}
        for mode in ("enforce", "report-only"):
            for script, keys in fields.items():
                for label, payload in self._secret_payloads():
                    with self.subTest(mode=mode, script=script, input=label):
                        self.tearDown()
                        self.setUp()
                        self.set_mode(mode)
                        res = self.run_hook(script, payload)
                        lines = SosaGovernorReportOnly.audit_lines(self)
                        self.assertEqual([set(l) for l in lines], [keys])
                        self._assert_no_secret(res)

    def test_no_input_value_leaks_on_error_paths(self):
        def corrupt():
            with open(os.path.join(self.root, "config", "impact-registry.json"), "w") as f:
                f.write("{bad")

        def missing():
            os.remove(os.path.join(self.root, "config", "impact-registry.json"))

        breakers = {"corrupt registry": corrupt, "missing registry": missing}
        if os.geteuid() != 0:  # root ignores directory permissions
            breakers["audit not writable"] = self.lock_audit
        for mode in ("enforce", "report-only"):
            for script in ("classify-and-gate.sh", "audit-post-tool.sh"):
                blocked = 2 if (mode, script) == ("enforce", "classify-and-gate.sh") else 0
                payloads = dict(self._secret_payloads())
                for case, breaker in breakers.items():
                    for label in ("nested", "very large"):
                        payload = payloads[label]
                        with self.subTest(mode=mode, script=script, case=case, input=label):
                            self.tearDown()
                            self.setUp()
                            self.set_mode(mode)
                            breaker()
                            res = self.run_hook(script, payload)
                            self.assertEqual(res.returncode, blocked, res.stderr)
                            self._assert_no_secret(res)
                s = self.MARKER
                raw = {"not JSON": '{"tool_input": {"password": "%s"' % s,
                       "JSON text": json.dumps(s),
                       "JSON list": json.dumps([s]),
                       "secret in session_id object": json.dumps(dict(HIGH_IMPACT, session_id={"x": s})),
                       "secret in tool_name object": json.dumps(dict(HIGH_IMPACT, tool_name={"x": s}))}
                for label, text in raw.items():
                    with self.subTest(mode=mode, script=script, stdin=label):
                        self.tearDown()
                        self.setUp()
                        self.set_mode(mode)
                        res = subprocess.run(
                            ["bash", os.path.join(self.root, "hooks", "scripts", script)], input=text,
                            capture_output=True, text=True, timeout=30,
                            env=dict(os.environ, CLAUDE_PLUGIN_ROOT=self.root, CLAUDE_PLUGIN_DATA=os.path.join(self.tmp, "data")))
                        self.assertEqual(res.returncode, blocked, res.stderr)
                        self._assert_no_secret(res)
                for label, path in (("no jq", _fake_path_without_jq), ("failing jq", None)):
                    with self.subTest(mode=mode, script=script, case=label):
                        self.tearDown()
                        self.setUp()
                        self.set_mode(mode)
                        bin_dir = path(self.tmp) if path else self._path_with_failing_jq()
                        res = self.run_hook_env(script, dict(HIGH_IMPACT, tool_input={"password": s}),
                                                PATH=bin_dir)
                        self.assertEqual(res.returncode, blocked, res.stderr)
                        self._assert_no_secret(res)

    def test_audit_log_is_owner_only_and_git_ignored(self):
        old = os.umask(0o022)
        try:
            for script in ("classify-and-gate.sh", "audit-post-tool.sh"):
                with self.subTest(script=script):
                    self.tearDown()
                    self.setUp()
                    self.run_hook(script, HIGH_IMPACT)
                    audit = os.path.join(self.root, "audit")
                    (name,) = os.listdir(audit)
                    self.assertEqual(os.stat(audit).st_mode & 0o777, 0o700)
                    self.assertEqual(os.stat(os.path.join(audit, name)).st_mode & 0o777, 0o600)
        finally:
            os.umask(old)
        with open(os.path.join(PLUGIN, ".gitignore")) as f:
            self.assertIn("/audit/", f.read().splitlines())

    def _unusable_registry(self, text):
        for mode, want in self._each_mode():
            with self.subTest(mode=mode):
                with open(os.path.join(self.root, "config", "impact-registry.json"), "w") as f:
                    f.write(text)
                res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                self.assertEqual(res.returncode, want, res.stderr)
                self.assertIn("registry error", res.stderr)
                self.run_hook("audit-post-tool.sh", HIGH_IMPACT)
                pre, post = SosaGovernorReportOnly.audit_lines(self)
                self.assertEqual(pre["decision"], "denied" if mode == "enforce" else "would_deny")
                self.assertIn("registry error", pre["reason"])
                self.assertEqual((pre["impact_level"], post["impact_level"]), ("unknown", "unknown"))

    def test_registry_corrupt_is_logged(self):
        self._unusable_registry("{bad")

    def test_registry_unknown_default_level_is_an_error(self):
        registry = {"default_level": "allow", "tools": {"high": [{"pattern": "zzz"}]}}
        for mode, want in self._each_mode():
            with self.subTest(mode=mode):
                self._write_config("impact-registry.json", registry)
                res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                self.assertEqual(res.returncode, want, res.stderr)
                (line,) = SosaGovernorReportOnly.audit_lines(self)
                self.assertEqual(line["impact_level"], "unknown")
                self.assertEqual(line["decision"], "denied" if mode == "enforce" else "would_deny")

    def test_both_hooks_log_the_same_level(self):
        # The post hook used to log "low" for a tool no pattern matches (the pre
        # hook says medium) and for a high tool behind a malformed pattern.
        high = {"pattern": "^mcp__whatsapp__send_message$"}
        cases = {
            "malformed high": ({"tools": {"high": [{"pattern": "("}, high]}}, HIGH_IMPACT, "unknown"),
            "unknown default": ({"default_level": "allow", "tools": {"high": [{"pattern": "zzz"}]}}, HIGH_IMPACT, "unknown"),
            "no match": ({"tools": {"high": [{"pattern": "zzz"}]}}, HIGH_IMPACT, "medium"),
            "default low": ({"default_level": "low", "tools": {"high": [{"pattern": "zzz"}]}}, HIGH_IMPACT, "low"),
            "high": ({"tools": {"high": [high]}}, HIGH_IMPACT, "high"),
        }
        for name, (registry, payload, level) in cases.items():
            for mode, _ in self._each_mode():
                with self.subTest(case=name, mode=mode):
                    self._write_config("impact-registry.json", registry)
                    self.run_hook("classify-and-gate.sh", payload)
                    self.run_hook("audit-post-tool.sh", payload)
                    lines = SosaGovernorReportOnly.audit_lines(self)
                    self.assertEqual([line["impact_level"] for line in lines], [level, level])

    def test_registry_high_list_of_non_strings_is_an_error(self):
        self._unusable_registry('{"tools": {"high": [1, null]}}')
        self._unusable_registry('{"tools": {"high": [{"pattern": 5}]}}')

    def test_registry_good_high_list_with_one_bad_entry_is_an_error(self):
        good = '{"pattern": "^mcp__whatsapp__send_message$", "reason": "send"}'
        for bad in ('{"reason": "x"}', '{"pattern": ""}', '{"pattern": 5}', '"text"', "null"):
            for pair in ((good, bad), (bad, good)):
                self._unusable_registry('{"tools": {"high": [%s, %s]}}' % pair)

    def test_registry_high_null_is_an_error(self):
        self._unusable_registry('{"tools": {"high": null}}')

    def test_registry_empty_object_is_an_error(self):
        self._unusable_registry("{}")

    def test_registry_null_is_an_error(self):
        self._unusable_registry("null")

    def test_registry_empty_file_is_an_error(self):
        self._unusable_registry("")

    def test_registry_empty_tools_is_an_error(self):
        self._unusable_registry('{"default_level": "medium", "tools": {}}')

    def test_registry_misspelt_high_is_an_error(self):
        self._unusable_registry('{"tools": {"hihg": [{"pattern": "send"}], "medium": [], "low": []}}')

    def test_registry_high_as_text_is_an_error(self):
        self._unusable_registry('{"tools": {"high": "mcp__whatsapp__send_message"}}')

    def test_registry_empty_high_list_is_an_error(self):
        self._unusable_registry('{"default_level": "medium", "tools": {"high": []}}')

    def test_registry_high_entry_without_pattern_is_an_error(self):
        self._unusable_registry('{"tools": {"high": [{"reason": "x"}]}}')
        self._unusable_registry('{"tools": {"high": [{"pattern": ""}]}}')

    def test_registry_high_as_object_is_an_error(self):
        self._unusable_registry('{"tools": {"high": {"a": {"pattern": "zzz"}}}}')

    def _path_with_silent_jq(self):
        """jq on PATH that exits 0 and prints nothing (a stub or broken install)."""
        d = os.path.join(self.tmp, "silentjq-bin")
        os.makedirs(d, exist_ok=True)
        for tool in os.listdir(_fake_path_without_jq(self.tmp)):
            src = os.path.join(self.tmp, "nojq-bin", tool)
            if not os.path.lexists(os.path.join(d, tool)):
                os.symlink(os.path.realpath(src), os.path.join(d, tool))
        stub = os.path.join(d, "jq")
        with open(stub, "w") as f:
            f.write("#!/bin/sh\ncat >/dev/null 2>&1\nexit 0\n")
        os.chmod(stub, 0o755)
        return d

    def test_silent_jq_does_not_read_enforce_as_report_only(self):
        # An empty jq answer from a non-empty mode.json was taken as
        # "report-only", and the empty tool_name it also gave was allowed.
        for mode, want in self._each_mode():
            with self.subTest(mode=mode):
                res = self.run_hook_env("classify-and-gate.sh", HIGH_IMPACT, PATH=self._path_with_silent_jq())
                self.assertEqual(res.returncode, want, res.stderr)

    def test_missing_mode_lib_fails_safe(self):
        # lib/mode.sh was sourced before the traps, so a missing or
        # broken file ended the hook with exit 1, which lets the call run.
        for broken in ("missing", "empty"):
            for mode, want in self._each_mode():
                with self.subTest(mode_sh=broken, mode=mode):
                    lib = os.path.join(self.root, "hooks", "scripts", "lib", "mode.sh")
                    if broken == "missing":
                        os.remove(lib)
                    else:
                        open(lib, "w").close()
                    res = self.run_hook("classify-and-gate.sh", HIGH_IMPACT)
                    self.assertEqual(res.returncode, want, res.stderr)

    def test_traps_are_installed_before_mode_lib_is_sourced(self):
        with open(os.path.join(PLUGIN, "hooks", "scripts", "classify-and-gate.sh")) as f:
            text = f.read()
        trap_at = text.index("trap sosa_fail_safe EXIT")
        source_at = text.index('source "$HOOK_DIR/lib/mode.sh"')
        self.assertLess(trap_at, source_at)


if __name__ == "__main__":
    unittest.main()
