"""No internal reference ships in this plugin.

The plugin is synced from a private source, so a sync can bring back internal
tracker ids, names, pull request numbers or paths. This fails when one does.
The patterns are generic on purpose, and the control below proves each one
can fail.
"""

import os
import re
import unittest

PLUGIN = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PUBLIC_CONTACT = "michal@msapps.mobi"  # the author email in every manifest of this marketplace

PATTERNS = {
    "a person's name": r"(?i)\bmichal\b",
    "a tracker": r"(?i)trello|\bcards?\s+`?[A-Za-z0-9]{8}\b",
    "a tracker id": r"\b(?=[A-Za-z0-9]*[a-z])(?=[A-Za-z0-9]*[A-Z])(?=[A-Za-z0-9]*\d)[A-Za-z0-9]{8}\b",
    "a pull request or review number": r"#\d{2,}\b|(?i:\b(?:review|PR|pull request)\s+#?\d{3,})",
    "an internal role or ruling": r"(?i)\b(?:cto|ruling|red-team|security researcher|board pack)\b",
    "an internal skill": r"/(?:opsagents?|board)-[a-z]",
    "an internal repo or rail": r"(?i)skills-and-plugins|\b[a-z]+-gateway\b",
    "a tool this plugin does not ship": r"\btools/[a-z_]{3,}",
    "a home folder": r"/Users/[A-Za-z]|/home/[a-z]",
}


def findings(text):
    text = text.replace(PUBLIC_CONTACT, "")
    return [(what, m.group(0)) for what, p in PATTERNS.items() for m in re.finditer(p, text)]


class PrivateText(unittest.TestCase):
    def test_nothing_internal_ships(self):
        seen = 0
        for folder, dirs, names in os.walk(PLUGIN):
            dirs[:] = [d for d in dirs if d not in ("audit", "__pycache__")]
            for name in names:
                path = os.path.join(folder, name)
                if os.path.samefile(path, __file__):
                    continue
                with open(path, encoding="utf-8") as f:
                    found = findings(os.path.relpath(path, PLUGIN) + "\n" + f.read())
                seen += 1
                with self.subTest(file=os.path.relpath(path, PLUGIN)):
                    self.assertEqual(found, [])
        self.assertGreater(seen, 12)

    def test_each_pattern_can_fail(self):
        samples = {
            "a person's name": "retired by Michal",
            "a tracker": "see card abcdefgh",
            "a tracker id": "(aB3dE6gH)",
            "a pull request or review number": "fixed in #1234",
            "an internal role or ruling": "a CTO ruling",
            "an internal skill": "run /board-example",
            "an internal repo or rail": "the example-gateway table",
            "a tool this plugin does not ship": "python3 tools/some_tool/run.py",
            "a home folder": "/Users/someone/code",
        }
        self.assertEqual(set(samples), set(PATTERNS))
        for what, text in samples.items():
            with self.subTest(pattern=what):
                self.assertIn(what, [w for w, _ in findings(text)])
        self.assertEqual(findings("mail " + PUBLIC_CONTACT + " about version 0.2.0"), [])


if __name__ == "__main__":
    unittest.main()
