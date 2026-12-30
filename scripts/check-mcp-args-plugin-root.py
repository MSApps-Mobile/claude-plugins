#!/usr/bin/env python3
"""
DO THE PLUGINS' LOCAL MCP SERVERS START FROM THE PLUGIN ROOT?

Trello jVl66yzN. opsagent-shopify declared `args: ["mcp-server/dist/server.js"]`,
a path relative to whatever cwd Claude Code starts the server in, not to the
plugin. An untrusted project could supply that file and have it run with the
plugin's credentials.

Checked: plugins/<p>/.mcp.json and `mcpServers` in
plugins/<p>/.claude-plugin/plugin.json (an object, a path to a JSON file, or a
list of either). Two rules per server:

1. PATHS. A `command` with a `/`, and every word of an `args` item that names a
   script, must be absolute or start with `${VAR}/`. A word names a script when it
   has a `/` or a `${...}` and ends in .js .jsx .mjs .cjs .py .sh .ts .tsx .mts .cts,
   when it starts with `./` or `../`, or when it is the first path after node,
   python, sh and the like (`node dist/server`, `node .`). For `--flag=value` the
   value is read. `~/` fails: only a shell expands it, and without one it is a
   folder named `~` in the cwd. `${CLAUDE_...}` must be CLAUDE_PLUGIN_ROOT or CLAUDE_PLUGIN_DATA, so a
   misspelling is caught, and so is CLAUDE_PROJECT_DIR, which is the project itself,
   like PWD. A default (`${VAR:-x}`) must be absolute. No `..` after a variable.
   Items are split at spaces and shell punctuation, so a path that contains a space
   can fail although it is anchored.
2. LAUNCHERS. npx, pnpx, bunx, and npm/pnpm/yarn/bun with exec, x or dlx look for
   the package in the cwd first (node_modules, .npmrc), so an anchored script path
   does not help. They fail, also behind `env` or `sh -c`. A server in
   KNOWN_LAUNCHERS is reported as a warning instead, with the card that fixes it.

Not checked: a bare file name with no `/` (`server.js`), `python -m`, `uv`/`uvx`,
a misspelled variable that does not start with CLAUDE, and what a script does
once it has started.

    check-mcp-args-plugin-root.py [--root .]     exit 1 on any problem
"""
import argparse
import glob
import json
import os
import re
import sys

SCRIPT_RE = re.compile(r"\.(?:[mc]?js|jsx|py|sh|[mc]?ts|tsx)$")
VAR_RE = re.compile(r"^\$\{([^}]*)\}(.*)$", re.S)
PLUGIN_VARS = ("CLAUDE_PLUGIN_ROOT", "CLAUDE_PLUGIN_DATA")
LAUNCHERS = {"npx", "pnpx", "bunx"}
MANAGERS = {"npm", "pnpm", "yarn", "bun"}
RUN_VERBS = {"exec", "x", "dlx"}
CWD_VARS = {"PWD", "OLDPWD", "INIT_CWD"}
WORD_SPLIT_RE = re.compile(r"[\s;|&()<>'\"`]+")
ASSIGN_RE = re.compile(r"^-{0,2}[A-Za-z_][\w-]*=(.*)$", re.S)
INTERPRETER_RE = re.compile(r"^(?:node|nodejs|deno|bun|tsx|ts-node|python[\d.]*|ruby|perl|php|sh|bash|zsh|dash)$")
INLINE_CODE = {"-c", "-e", "-m", "-p", "--eval", "--print"}

# (plugin, server) -> the card that replaces the launcher. Remove the entry with the fix.
KNOWN_LAUNCHERS = {("apify-scraper", "apify"): "zSXbpdTh"}


def workflow_text(message):
    """Escape a message for a `::error::` line, as check-lsp-config.py does, so a
    CR/LF inside a JSON value cannot start a new (forged) workflow command."""
    return message.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def path_problem(value):
    """Why this path does not stay out of the cwd, or None."""
    m = VAR_RE.match(value)
    if not m:
        return None if value.startswith("/") else "is cwd-relative; use ${CLAUDE_PLUGIN_ROOT}/..."
    var, rest = m.groups()
    var, has_default, default = var.partition(":-")
    if has_default and not default.startswith("/"):
        return f"falls back to '{default}', which is cwd-relative, when ${{{var}}} is unset"
    if var in CWD_VARS:
        return f"starts with ${{{var}}}, which is the cwd; use ${{CLAUDE_PLUGIN_ROOT}}/..."
    if var.upper().startswith("CLAUDE") and var not in PLUGIN_VARS:
        return f"starts with ${{{var}}}, which is not a plugin directory; use ${{CLAUDE_PLUGIN_ROOT}}/..."
    if not rest.startswith("/"):
        return f"has no / after ${{{var}}}"
    if ".." in rest.split("/"):
        return f"leaves ${{{var}}} through .."
    return None


def launcher(tokens):
    """The package launcher these command tokens run, or None."""
    names = [os.path.basename(w) for t in tokens for w in t.split()]
    for i, n in enumerate(names):
        if n in LAUNCHERS:
            return n
        if n in MANAGERS:
            verb = next((w for w in names[i + 1:] if w in RUN_VERBS), None)
            if verb:
                return f"{n} {verb}"
    return None


def script_words(command, args):
    """The words of `args` that name a script (docstring, rule 1), in order."""
    words = []
    for w in (w for a in args for w in WORD_SPLIT_RE.split(a) if w):
        m = ASSIGN_RE.match(w)
        words.append(m.group(1) if m else w)
    found = {i for i, w in enumerate(words)
             if (("/" in w or "${" in w) and SCRIPT_RE.search(w)) or w.startswith(("./", "../", "~/"))}
    for start, w in enumerate([command] + words):
        if not INTERPRETER_RE.match(os.path.basename(w)):
            continue
        for i in range(start, len(words)):
            if words[i] in INLINE_CODE:
                break
            if words[i].startswith(("-", "@")) or "://" in words[i]:
                continue
            if "/" in words[i] or words[i] in (".", ".."):
                found.add(i)
                break
            if SCRIPT_RE.search(words[i]):
                break
    return [words[i] for i in sorted(found)]


def server_problems(cfg):
    """(path problems, launcher or None) of one server entry."""
    command = cfg.get("command")
    command = command if isinstance(command, str) else ""
    args = cfg.get("args")
    args = [a for a in args if isinstance(a, str)] if isinstance(args, list) else []
    paths = [("command", command)] if "/" in command else []
    paths += [("arg", w) for w in script_words(command, args)]
    out = [f"{kind} '{p}' {why}" for kind, p in paths for why in [path_problem(p)] if why]
    return out, launcher([command] + args)


def load(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def server_maps(pdir, problems):
    """Every (file, servers) map the plugin declares."""
    mcp = os.path.join(pdir, ".mcp.json")
    manifest = os.path.join(pdir, ".claude-plugin", "plugin.json")
    todo = [(mcp, None)] if os.path.isfile(mcp) else []
    if os.path.isfile(manifest):
        try:
            declared = load(manifest)
        except ValueError as e:
            problems.append(f"{manifest}: invalid JSON ({e})")
            declared = {}
        declared = declared.get("mcpServers") if isinstance(declared, dict) else None
        for item in declared if isinstance(declared, list) else [declared]:
            if isinstance(item, str):
                todo.append((os.path.join(pdir, item.replace("${CLAUDE_PLUGIN_ROOT}/", "")), None))
            elif item is not None:
                todo.append((manifest, item))
    for path, servers in todo:
        if servers is None:
            try:
                data = load(path)
            except (OSError, ValueError) as e:
                problems.append(f"{path}: cannot read the MCP servers ({e})")
                continue
            servers = data.get("mcpServers", data) if isinstance(data, dict) else data
        if isinstance(servers, dict):
            yield path, servers
        else:
            problems.append(f"{path}: mcpServers is not an object, so its servers were not checked")


def check(root, known=None):
    """(problems, warnings) over every plugin under root."""
    known = KNOWN_LAUNCHERS if known is None else known
    problems, warnings, used = [], [], set()
    for pdir in sorted(glob.glob(os.path.join(root, "plugins", "*"))):
        plugin = os.path.basename(pdir)
        for path, servers in server_maps(pdir, problems):
            for name, cfg in servers.items():
                if not isinstance(cfg, dict):
                    problems.append(f"{path}: server '{name}' is not an object")
                    continue
                bad, run = server_problems(cfg)
                problems += [f"{path}: server '{name}' {b}" for b in bad]
                if not run:
                    continue
                text = f"{path}: server '{name}' starts through {run}, which looks for the package in the cwd first"
                card = known.get((plugin, name))
                if card:
                    used.add((plugin, name))
                    warnings.append(f"{text} (known, card {card})")
                else:
                    problems.append(f"{text}; ship a bundled server and start it with node ${{CLAUDE_PLUGIN_ROOT}}/...")
        for key in sorted(k for k in known if k[0] == plugin and k not in used):
            problems.append(f"{pdir}: server '{key[1]}' no longer needs its KNOWN_LAUNCHERS entry; remove it")
    return problems, warnings


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    problems, warnings = check(ap.parse_args().root)
    for p in problems:
        print("::error::" + workflow_text(p))
    for w in warnings:
        print("::warning::" + workflow_text(w))
    if not problems:
        tail = f", except {len(warnings)} known launcher(s) listed above" if warnings else ""
        print("OK: no local MCP server starts from the cwd" + tail)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
