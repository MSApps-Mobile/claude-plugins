#!/usr/bin/env python3
"""
DO THE PLUGINS' LOCAL MCP SERVERS START FROM THE PLUGIN ROOT?

Trello jVl66yzN. opsagent-shopify declared `args: ["mcp-server/dist/server.js"]`,
a path relative to whatever cwd Claude Code starts the server in, not to the
plugin. Every local server must anchor a script path at `${CLAUDE_PLUGIN_ROOT}`.

Checked: plugins/<p>/.mcp.json and the inline `mcpServers` object of
plugins/<p>/.claude-plugin/plugin.json. An `args` item is flagged when it is a
relative path to a script (contains `/`, ends in .js .mjs .cjs .py .sh .ts,
and does not resolve to an absolute path once `${CLAUDE_PLUGIN_ROOT}` is
substituted with the plugin directory, as the runtime does; `~` and a leading user ${VAR} are left alone).

    check-mcp-args-plugin-root.py [--root .]     exit 1 on any problem
"""
import argparse
import glob
import json
import os
import re
import sys

SCRIPT_RE = re.compile(r"\.(?:m?js|cjs|py|sh|ts)$")


def resolve(arg, plugin_dir):
    """Resolve an arg the way the runtime does: ${CLAUDE_PLUGIN_ROOT} becomes the plugin dir."""
    return arg.replace("${CLAUDE_PLUGIN_ROOT}", plugin_dir)


def bad_args(servers, plugin_dir="/plugin-root"):
    out = []
    if not isinstance(servers, dict):
        return out
    for name, cfg in servers.items():
        args = cfg.get("args") if isinstance(cfg, dict) else None
        for a in args if isinstance(args, list) else []:
            if not (isinstance(a, str) and "/" in a and SCRIPT_RE.search(a)):
                continue
            r = resolve(a, plugin_dir)
            # a script path must resolve absolute; a leading user-supplied ${VAR}
            # (e.g. ${ZOHO_MAIL_MCP_PATH}) is the user's own root, left alone
            if not (os.path.isabs(r) or a.startswith(("~", "${"))):
                out.append((name, a))
    return out


def check(root):
    problems = []
    for pdir in sorted(glob.glob(os.path.join(root, "plugins", "*"))):
        for rel in (".mcp.json", os.path.join(".claude-plugin", "plugin.json")):
            path = os.path.join(pdir, rel)
            if not os.path.isfile(path):
                continue
            try:
                data = json.load(open(path))
            except ValueError as e:
                problems.append(f"{path}: invalid JSON ({e})")
                continue
            servers = data.get("mcpServers", data) if isinstance(data, dict) else None
            for name, a in bad_args(servers, os.path.abspath(pdir)):
                problems.append(f"{path}: server '{name}' arg '{a}' is cwd-relative; "
                                f"use ${{CLAUDE_PLUGIN_ROOT}}/{a}")
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    probs = check(ap.parse_args().root)
    for p in probs:
        print("::error::" + p)
    if not probs:
        print("OK: every local MCP server script arg is anchored")
    return 1 if probs else 0


if __name__ == "__main__":
    sys.exit(main())
