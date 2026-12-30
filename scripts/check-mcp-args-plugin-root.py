#!/usr/bin/env python3
"""
DO THE PLUGINS' LOCAL MCP SERVERS START FROM THE PLUGIN ROOT?

Trello jVl66yzN. opsagent-shopify declared `args: ["mcp-server/dist/server.js"]`,
a path relative to whatever cwd Claude Code starts the server in, not to the
plugin. An untrusted project could supply that file and have it run with the
plugin's credentials.

Checked: plugins/<p>/.mcp.json and `mcpServers` in
plugins/<p>/.claude-plugin/plugin.json (an object, a path to a JSON file, or a
list of either). An entry, manifest or file that cannot be read is a problem, never
a pass. Three rules per server:

1. PATHS. A `command` with a `/`, and every word of an `args` item that names a
   script, must be absolute or start with `${VAR}/`. A word names a script when it
   has a `/` or a `${...}` and ends in .js .jsx .mjs .cjs .py .sh .ts .tsx .mts .cts,
   when it starts with `./` or `../`, when it is a path given to node, python, sh,
   env, nohup and the like up to and including the script (`node server.js`,
   `node dist/server`, `node .`, `node --import x/y`), or when it is any path in a
   shell's `-c` string. For `--flag=value` the value is read. `~/` fails: only a shell expands it, and
   without one it is a folder named `~` in the cwd. `${CLAUDE_...}` must be
   CLAUDE_PLUGIN_ROOT or CLAUDE_PLUGIN_DATA, so a misspelling is caught, and so is
   CLAUDE_PROJECT_DIR, which is the project itself, like PWD. A default
   (`${VAR:-x}`) must be absolute. No `..` after a variable. Items are split at
   spaces and shell punctuation, so an anchored path with a space in it can fail.
2. LAUNCHERS. npx, pnpx, bunx, and npm/pnpm/yarn/bun with exec, x or dlx look for
   the package in the cwd first (node_modules, .npmrc), so an anchored script path
   does not help. They fail, also behind `env` or `sh -c`. A server in
   KNOWN_LAUNCHERS is reported as a warning instead, with the card that fixes it.
3. ENV. A variable in LOADER_ENV_RE (NODE_OPTIONS, PYTHONPATH, PATH and the like) makes
   an anchored script load other code. Setting one fails, in `env` or as NAME=value in
   `args`. Its value is not read, so an anchored one fails too.

Not checked: a variable that loads code and is not in LOADER_ENV_RE, `mcpServers`
written directly in marketplace.json, `python -m`, a bare file name given to `uv` or another program that is
not listed in INTERPRETER_RE (`uv run main.py`), a bare name without an extension right
after an option (`node --enable-source-maps server`; it could be that option's value),
a bare program name (found on PATH),
a misspelled variable that does not start with CLAUDE, a `cd` inside `sh -c`, and
what a script does once it has started. A script right after an option looks like
that option's value, so a relative path among the script's own args then fails too.
So does one that is plain data in a `-c` string. Both are on purpose.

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
# Variables that make an interpreter, shell or loader run or look up other code.
LOADER_ENV_RE = re.compile(
    r"^(?:NODE_OPTIONS|NODE_PATH|BUN_OPTIONS|PYTHON(?:PATH|HOME|STARTUP)|RUBY(?:OPT|LIB)|GEM_(?:HOME|PATH)"
    r"|BUNDLE_GEMFILE|PERL5(?:OPT|LIB|DB)|PERLLIB|PHPRC|PHP_INI_SCAN_DIR|BASH_ENV|ENV|ZDOTDIR|PATH|CLASSPATH"
    r"|JAVA_TOOL_OPTIONS|JDK_JAVA_OPTIONS|_JAVA_OPTIONS|LD_\w+|DYLD_\w+)$")
CWD_VARS = {"PWD", "OLDPWD", "INIT_CWD"}
WORD_SPLIT_RE = re.compile(r"[\s;|&()<>'\"`]+")
ASSIGN_RE = re.compile(r"^-{0,2}[A-Za-z_][\w-]*=(.*)$", re.S)
# Programs that run the script or program they are given: interpreters, then wrappers.
INTERPRETER_RE = re.compile(
    r"^(?:node|nodejs|deno|bun|tsx|ts-node|python[\d.]*|ruby|perl|php|sh|bash|zsh|dash|ksh|fish"
    r"|env|nohup|time|nice|timeout|setsid|sudo|exec|stdbuf|xargs|arch|caffeinate)$")
# Of those, the ones whose first plain word is always the script, with or without an extension.
SCRIPT_FIRST_RE = re.compile(r"^(?:node|nodejs|tsx|ts-node|python[\d.]*|ruby|perl|php|sh|bash|zsh|dash|ksh|fish)$")
SHELL_RE = re.compile(r"^(?:sh|bash|zsh|dash|ksh|fish)$")
SHELL_C_RE = re.compile(r"^-[A-Za-z]*c[A-Za-z]*$")
# After these the interpreter runs inline code or a module, so no script path follows.
INLINE_CODE = [
    (SHELL_RE, SHELL_C_RE),
    (re.compile(r"^python"), re.compile(r"^-[cm]$")),
    (re.compile(r"^(?:ruby|perl)$"), re.compile(r"^-[eE]$")),
    (re.compile(r"^php$"), re.compile(r"^-r$")),
    (re.compile(r"^(?:node|nodejs|bun|tsx|ts-node)$"), re.compile(r"^(?:-e|-p|-pe|--eval|--print)$")),
]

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


def is_path(word):
    return ("/" in word or word in (".", "..")) and not word.startswith("@") and "://" not in word


def shell_paths(command, args):
    """Every path in the args from a shell's `-c` on. Which of them the shell runs
    depends on wrappers and keywords (`nohup x/y`, `. x/y`, `if ...; then x/y`), so
    none is assumed to be plain data."""
    shell = bool(SHELL_RE.match(os.path.basename(command)))
    for i, a in enumerate(args):
        if shell and SHELL_C_RE.match(a):
            words = [w for rest in args[i + 1:] for w in WORD_SPLIT_RE.split(rest)]
            return [w for w in words if "/" in w and is_path(w) and not ASSIGN_RE.match(w)]
        shell = shell or bool(SHELL_RE.match(os.path.basename(a)))
    return []


def interpreter_paths(name, words):
    """Indexes of the paths `name` is given up to and including its script.

    Which options take a value differs per interpreter (`-I` is a plain flag for
    python and a directory for perl), so none is assumed: a path right after an
    option is checked, and the scan goes on to the next one."""
    inline = next((flag for who, flag in INLINE_CODE if who.match(name)), None)
    found, after_option = [], False
    for i, (flag, w) in words:
        if flag and not flag.startswith("-"):
            continue  # NAME=value
        maybe_value, after_option = flag or after_option, False
        if not flag and inline and inline.match(w):
            break
        if not flag and w.startswith("-"):
            after_option = True
        elif is_path(w):
            found.append(i)
            if not maybe_value:
                break
        elif SCRIPT_RE.search(w) or (not maybe_value and SCRIPT_FIRST_RE.match(name)):
            found.append(i)  # a bare name is looked up in the cwd
            if not maybe_value:
                break
    return found


def split_args(args):
    """(flag of a --flag=value or NAME=value word or "", the word or that value) per word."""
    words = []
    for w in (w for a in args for w in WORD_SPLIT_RE.split(a) if w):
        m = ASSIGN_RE.match(w)
        words.append((w[:m.start(1) - 1], m.group(1)) if m else ("", w))
    return words


def script_words(command, args):
    """The words of `args` that name a script (docstring, rule 1), in order."""
    words = split_args(args)
    found = {i for i, (_, w) in enumerate(words)
             if (("/" in w or "${" in w) and SCRIPT_RE.search(w)) or w.startswith(("./", "../", "~/"))}
    for start, w in enumerate([command] + [w for _, w in words]):
        name = os.path.basename(w)
        if INTERPRETER_RE.match(name):
            found.update(interpreter_paths(name, list(enumerate(words))[start:]))
    paths = [words[i][1] for i in sorted(found)]
    return paths + [w for w in shell_paths(command, args) if w not in paths]


def server_problems(cfg):
    """(path problems, launcher or None) of one server entry."""
    command, args, env = cfg.get("command", ""), cfg.get("args", []), cfg.get("env", {})
    if not isinstance(command, str):
        return ["has a command that is not a string, so it was not checked"], None
    if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
        return ["has args that are not a list of strings, so it was not checked"], None
    if not isinstance(env, dict) or not all(isinstance(v, str) for v in env.values()):
        return ["has an env that is not a map of strings, so it was not checked"], None
    paths = [("command", command)] if "/" in command else []
    paths += [("arg", w) for w in script_words(command, args)]
    out = [f"{kind} '{p}' {why}" for kind, p in paths for why in [path_problem(p)] if why]
    # Names in `env` ignore case (Windows does); in args, `path=x` is more likely plain data.
    loaders = [k for k in env if LOADER_ENV_RE.match(k.upper())]
    loaders += [k for k, _ in split_args(args) if LOADER_ENV_RE.match(k)]
    out += [f"sets {k}, which can load code from the cwd" for k in loaders]
    return out, launcher([command] + args)


def load(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def server_maps(pdir, problems):
    """Every (file, servers) map the plugin declares."""
    mcp = os.path.join(pdir, ".mcp.json")
    manifest = os.path.join(pdir, ".claude-plugin", "plugin.json")
    todo = [(mcp, None)] if os.path.lexists(mcp) else []  # lexists: a broken link is a problem
    if os.path.lexists(manifest):
        try:
            declared = load(manifest)
        except (OSError, ValueError) as e:
            problems.append(f"{manifest}: cannot read the manifest ({e})")
            declared = {}
        if not isinstance(declared, dict):
            problems.append(f"{manifest}: not an object, so its servers were not checked")
            declared = {}
        declared = declared.get("mcpServers")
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
