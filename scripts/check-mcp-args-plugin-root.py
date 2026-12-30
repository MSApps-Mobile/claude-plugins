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
   python, sh and the like (`node dist/server`, `node .`), a value of a preload
   option (`--import x/y`), or the program a shell's `-c` string starts. For
   `--flag=value` the value is read. `~/` fails: only a shell expands it, and
   without one it is a folder named `~` in the cwd. `${CLAUDE_...}` must be
   CLAUDE_PLUGIN_ROOT or CLAUDE_PLUGIN_DATA, so a misspelling is caught, and so is
   CLAUDE_PROJECT_DIR, which is the project itself, like PWD. A default
   (`${VAR:-x}`) must be absolute. No `..` after a variable. Items are split at
   spaces and shell punctuation, so an anchored path with a space in it can fail.
2. LAUNCHERS. npx, pnpx, bunx, and npm/pnpm/yarn/bun with exec, x or dlx look for
   the package in the cwd first (node_modules, .npmrc), so an anchored script path
   does not help. They fail, also behind `env` or `sh -c`. A server in
   KNOWN_LAUNCHERS is reported as a warning instead, with the card that fixes it.

Not checked: a bare file name with no `/` (`server.js`), `python -m`, `uv`/`uvx`,
a misspelled variable that does not start with CLAUDE, an extensionless script
after an option whose value has a `/` and that is not in VALUE_OPTIONS, a `cd`
inside `sh -c`, and what a script does once it has started.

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
SHELL_RE = re.compile(r"^(?:sh|bash|zsh|dash)$")
SHELL_C_RE = re.compile(r"^-[A-Za-z]*c$")
COMMAND_SPLIT_RE = re.compile(r"[;|&()`\n]+")
# After these the interpreter runs inline code or a module, so no script path follows.
INLINE_CODE = [
    (SHELL_RE, SHELL_C_RE),
    (re.compile(r"^python"), re.compile(r"^-[cm]$")),
    (re.compile(r"^(?:ruby|perl)$"), re.compile(r"^-[eE]$")),
    (re.compile(r"^php$"), re.compile(r"^-r$")),
    (re.compile(r"^(?:node|nodejs|bun|tsx|ts-node)$"), re.compile(r"^(?:-e|-p|-pe|--eval|--print)$")),
]
# Options that take a value before the script. The first kind loads code from it.
CODE_OPTIONS = {"-r", "--require", "--import", "--loader", "--experimental-loader", "--preload"}
VALUE_OPTIONS = {"-C", "--conditions", "--env-file", "--env-file-if-exists", "--tsconfig", "--config", "--title",
                 "-W", "-X", "-I", "-o", "-O"}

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


def shell_commands(command, args):
    """The program each command in a shell's `-c` string starts."""
    out, shell = [], bool(SHELL_RE.match(os.path.basename(command)))
    for i, a in enumerate(args):
        if shell and i and SHELL_C_RE.match(args[i - 1]):
            for part in COMMAND_SPLIT_RE.split(a):
                words = [w for w in WORD_SPLIT_RE.split(part) if w]
                out += next(([w] for w in words if w not in ("exec", "env", "command") and not ASSIGN_RE.match(w)), [])
        shell = shell or bool(SHELL_RE.match(os.path.basename(a)))
    return [w for w in out if "/" in w]


def interpreter_paths(name, words):
    """Indexes of the code paths `name` loads from the words after it: preloads, then the script."""
    inline = next((flag for who, flag in INLINE_CODE if who.match(name)), None)
    found, option = [], None
    for i, (flag, w) in words:
        before, option = option, None
        is_path = ("/" in w or w in (".", "..")) and not w.startswith("@") and "://" not in w
        if flag or before:
            if is_path and (flag or before) in CODE_OPTIONS:
                found.append(i)
        elif inline and inline.match(w):
            break
        elif w.startswith("-"):
            option = w if w in CODE_OPTIONS | VALUE_OPTIONS else None
        elif is_path:
            return found + [i]
        elif SCRIPT_RE.search(w):
            break
    return found


def script_words(command, args):
    """The words of `args` that name a script (docstring, rule 1), in order."""
    words = []  # (flag of a --flag=value word or "", the word or that value)
    for w in (w for a in args for w in WORD_SPLIT_RE.split(a) if w):
        m = ASSIGN_RE.match(w)
        words.append((w[:m.start(1) - 1], m.group(1)) if m else ("", w))
    found = {i for i, (_, w) in enumerate(words)
             if (("/" in w or "${" in w) and SCRIPT_RE.search(w)) or w.startswith(("./", "../", "~/"))}
    for start, w in enumerate([command] + [w for _, w in words]):
        name = os.path.basename(w)
        if INTERPRETER_RE.match(name):
            found.update(interpreter_paths(name, list(enumerate(words))[start:]))
    paths = [words[i][1] for i in sorted(found)]
    return paths + [w for w in shell_commands(command, args) if w not in paths]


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
