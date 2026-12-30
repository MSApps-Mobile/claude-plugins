#!/usr/bin/env python3
"""
Trello ZfYaOKs4 - the negative control for check-plugin-name.sh.

The guard is the one shell copy of the plugin-name rule (^[a-z0-9][a-z0-9-]*$) that the
validate and tests jobs run first, on a name that comes from the PR's own file
paths. A guard whose refuse branch has never been executed proves nothing, so
this runs it on good names (must exit 0) and hostile names (must exit 1 and
print an ::error:: annotation). Names are passed as argv, never through a shell.

Run: python3 scripts/check-plugin-name.test.py
Exit 0 = every case behaved as declared, INCLUDING the ones that must refuse.
"""

import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "check-plugin-name.sh")

GOOD = [
    "a",
    "opsagent-shopify",
    "token-efficiency-audit",
    "plugin2",
    "123",
    "a-b-1",
]

HOSTILE = [
    ("empty", ""),
    ("leading dash option-like", "-rf"),
    ("leading double dash", "--help"),
    ("dash alone", "-"),
    ("double dash alone", "--"),
    ("leading dash then name", "-a"),
    ("path traversal", "../x"),
    ("dotdot", ".."),
    ("dot", "."),
    ("slash", "a/b"),
    ("absolute path", "/etc/passwd"),
    ("backslash", "a\\b"),
    ("space", "a b"),
    ("leading space", " a"),
    ("trailing space", "a "),
    ("command substitution", "$(id)"),
    ("backticks", "`id`"),
    ("semicolon", "a;b"),
    ("ampersand", "a&b"),
    ("pipe", "a|b"),
    ("redirect", "a>b"),
    ("single quote", "a'b"),
    ("double quote", 'a"b'),
    ("dollar", "a$b"),
    ("glob star", "a*"),
    ("glob question", "a?"),
    ("uppercase", "Plugin"),
    ("underscore", "a_b"),
    ("dot in name", "a.b"),
    ("newline inside", "a\nb"),
    ("trailing newline", "a\n"),
    ("newline then payload", "a\n$(id)"),
    ("tab", "a\tb"),
    ("unicode", "café"),
    ("null-like text", "a\\0b"),
]

failures = []


def run(args):
    return subprocess.run(["bash", SCRIPT, *args], capture_output=True, text=True)


def expect(label, args, want_rc):
    p = run(args)
    out = p.stdout + p.stderr
    ok = p.returncode == want_rc
    if want_rc == 1:
        ok = ok and "::error::" in out
    else:
        ok = ok and "::error" not in out
    print(f"{'ok  ' if ok else 'FAIL'} {label}: rc={p.returncode} (want {want_rc})")
    if not ok:
        failures.append(label)


for name in GOOD:
    expect(f"good {name!r}", [name], 0)

for label, name in HOSTILE:
    expect(f"hostile {label} {name!r}", [name], 1)

# A leading-dash name reaches the guard as a plain argument (bash does not parse
# arguments after the script path as its own options), so the guard must refuse it.
expect("end-of-options marker then name", ["--", "--help"], 1)

# The guard also refuses a wrong argument count.
expect("no argument", [], 1)
expect("two arguments", ["a", "b"], 1)

if failures:
    print(f"\n{len(failures)} case(s) misbehaved: {', '.join(failures)}")
    sys.exit(1)
print(f"\nall {len(GOOD) + len(HOSTILE) + 3} cases behaved as declared")
