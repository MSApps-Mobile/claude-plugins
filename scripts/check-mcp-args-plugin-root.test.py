#!/usr/bin/env python3
"""Negative control for check-mcp-args-plugin-root.py (card jVl66yzN)."""
import importlib.util
import json
import os
import sys
import tempfile

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("chk", os.path.join(here, "check-mcp-args-plugin-root.py"))
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)


def run(servers, inline=True):
    with tempfile.TemporaryDirectory() as root:
        pd = os.path.join(root, "plugins", "p")
        os.makedirs(os.path.join(pd, ".claude-plugin"))
        if inline:
            json.dump({"name": "p", "mcpServers": servers}, open(os.path.join(pd, ".claude-plugin", "plugin.json"), "w"))
        else:
            json.dump({"mcpServers": servers}, open(os.path.join(pd, ".mcp.json"), "w"))
        return chk.check(root)


def srv(a):
    return {"s": {"command": "node", "args": a}}


fails = []
for label, got, want in [
    ("relative inline red", bool(run(srv(["mcp-server/dist/server.js"]))), True),
    ("relative .mcp.json red", bool(run(srv(["server/index.js"]), inline=False)), True),
    ("anchored green", bool(run(srv(["${CLAUDE_PLUGIN_ROOT}/mcp-server/dist/server.js"]))), False),
    ("npx package green", bool(run({"s": {"command": "npx", "args": ["-y", "@scope/pkg"]}})), False),
    ("user var root green", bool(run(srv(["${MY_SERVER_DIR}/x/server.js"]))), False),
    ("root not leading red", bool(run(srv(["x/${CLAUDE_PLUGIN_ROOT}/server.js"]))), True),
    ("flag green", bool(run(srv(["--port", "3000"]))), False),
]:
    if got != want:
        fails.append(label)
if fails:
    print("FAIL: " + ", ".join(fails))
    sys.exit(1)
print("OK: 7 cases")
