#!/usr/bin/env python3
"""Negative controls for check-mcp-args-plugin-root.py (card jVl66yzN)."""
import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("chk", os.path.join(here, "check-mcp-args-plugin-root.py"))
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)

ROOT = "${CLAUDE_PLUGIN_ROOT}"


@contextlib.contextmanager
def tree(manifest=None, mcp=None, extra=None):
    with tempfile.TemporaryDirectory() as root:
        pd = os.path.join(root, "plugins", "p")
        os.makedirs(os.path.join(pd, ".claude-plugin"))
        files = {".claude-plugin/plugin.json": manifest, ".mcp.json": mcp, **(extra or {})}
        for rel, data in files.items():
            if data is not None:
                with open(os.path.join(pd, rel), "w", encoding="utf-8") as fh:
                    fh.write(data if isinstance(data, str) else json.dumps(data))
        yield root


def check(known=None, **files):
    with tree(**files) as root:
        return chk.check(root, known or {})


def node(*args):
    return {"s": {"command": "node", "args": list(args)}}


def red(servers):
    return bool(check(manifest={"name": "p", "mcpServers": servers})[0])


def env(value, args=(ROOT + "/s.js",)):
    return red({"s": {"command": "node", "args": list(args), "env": value}})


def broken_link(rel):
    """Problems of a plugin whose file `rel` is a link to nothing."""
    with tree() as root:
        os.symlink("missing.json", os.path.join(root, "plugins", "p", rel))
        return bool(chk.check(root, {})[0])


NPX = {"s": {"command": "npx", "args": ["--yes", "tsx@4.19.2", ROOT + "/index.ts"]}}
KNOWN = {("p", "s"): "abc"}

cases = [
    # paths
    ("relative arg", red(node("mcp-server/dist/server.js")), True),
    ("anchored arg", red(node(ROOT + "/mcp-server/dist/server.js")), False),
    ("plugin data arg", red(node("${CLAUDE_PLUGIN_DATA}/x/server.js")), False),
    ("absolute arg", red(node("/opt/x/server.js")), False),
    ("home arg is not expanded", red(node("~/x/server.js")), True),
    ("home command is not expanded", red({"s": {"command": "~/bin/server"}}), True),
    ("relative default", red(node("${X:-.}/server.js")), True),
    ("relative default of the plugin root", red(node("${CLAUDE_PLUGIN_ROOT:-.}/server.js")), True),
    ("empty default", red(node("${X:-}/server.js")), True),
    ("absolute default", red(node("${X:-/opt/x}/server.js")), False),
    ("misspelled variable with an absolute default", red(node("${CLAUDE_PLUGN_ROOT:-/opt/x}/server.js")), True),
    ("PWD is the cwd", red(node("${PWD}/server.js")), True),
    ("relative arg without an extension", red(node("./server")), True),
    ("parent arg without an extension", red(node("../server")), True),
    ("node dist/server", red(node("dist/server")), True),
    ("node with a flag value first", red(node("--require", "foo", "dist/server")), True),
    ("node .", red(node(".")), True),
    ("anchored arg without an extension", red(node(ROOT + "/dist/server")), False),
    ("data after an anchored script", red(node(ROOT + "/s.js", "--model", "vendor/name")), False),
    ("scoped package name", red(node("--import", "@scope/pkg", ROOT + "/s.js")), False),
    ("python -m", red({"s": {"command": "python3", "args": ["-m", "pkg", "a/b"]}}), False),
    ("versioned python", red({"s": {"command": "/usr/bin/python3.11", "args": ["src/main"]}}), True),
    ("several words, script last", red({"s": {"command": "sh", "args": ["-c", "node ./server.js"]}}), True),
    ("several words, script in the middle", red({"s": {"command": "sh", "args": ["-c", "node src/server.js --port 3"]}}), True),
    ("several words, no extension", red({"s": {"command": "sh", "args": ["-c", "exec node dist/server"]}}), True),
    ("several words, anchored and quoted", red({"s": {"command": "sh", "args": ["-c", 'exec node "' + ROOT + '/s.js" --port 3']}}), False),
    ("flag=relative", red(node("--import=./hook.mjs", ROOT + "/s.js")), True),
    ("flag=anchored", red(node("--import=" + ROOT + "/hook.mjs", ROOT + "/s.js")), False),
    ("anchored flag=value, then a relative script", red(node("--import=" + ROOT + "/hook.mjs", "dist/server")), True),
    ("anchored flag value, then a relative script", red(node("--import", ROOT + "/hook.mjs", "dist/server")), True),
    ("env file, then a relative script", red(node("--env-file", ROOT + "/.env", "dist/server")), True),
    ("relative preload without an extension", red(node("-r", "lib/hook", ROOT + "/s.js")), True),
    ("relative preload with =", red(node("--require=lib/hook", ROOT + "/s.js")), True),
    ("anchored preload and script", red(node("--import", ROOT + "/hook.mjs", ROOT + "/dist/server")), False),
    ("bash -e script", red({"s": {"command": "bash", "args": ["-e", "bin/start"]}}), True),
    ("bash -e anchored script", red({"s": {"command": "bash", "args": ["-e", ROOT + "/bin/start"]}}), False),
    ("node -p is inline", red(node("-p", "1", "a/b")), False),
    ("python -E is a plain flag", red({"s": {"command": "python3", "args": ["-E", "src/main"]}}), True),
    ("sh -c relative program", red({"s": {"command": "sh", "args": ["-c", "bin/server"]}}), True),
    ("sh -c relative program after &&", red({"s": {"command": "bash", "args": ["-lc", "true && A=1 exec bin/server --x"]}}), True),
    ("env sh -c relative program", red({"s": {"command": "env", "args": ["sh", "-c", "bin/server"]}}), True),
    ("sh -c anchored program", red({"s": {"command": "sh", "args": ["-c", ROOT + "/bin/server --port 3"]}}), False),
    ("sh -c absolute wrapper", red({"s": {"command": "sh", "args": ["-c", "/usr/bin/nohup bin/server"]}}), True),
    ("python -I then a relative script", red({"s": {"command": "python3", "args": ["-I", "src/main"]}}), True),
    ("python -O then a relative script", red({"s": {"command": "python3", "args": ["-O", "src/main"]}}), True),
    ("bash -C then a relative script", red({"s": {"command": "bash", "args": ["-C", "bin/start"]}}), True),
    ("unknown option then a relative script", red(node("--some-new-flag", "dist/server")), True),
    ("unknown option value, then a relative script", red(node("--some-new-flag", ROOT + "/x", "dist/server")), True),
    ("python -I then an anchored script", red({"s": {"command": "python3", "args": ["-I", ROOT + "/src/main"]}}), False),
    ("perl -I then an anchored script", red({"s": {"command": "perl", "args": ["-I", ROOT + "/lib", ROOT + "/bin/x"]}}), False),
    ("sh -c nohup", red({"s": {"command": "bash", "args": ["-lc", "nohup bin/server"]}}), True),
    ("sh -c exec -a", red({"s": {"command": "bash", "args": ["-c", "exec -a x bin/server"]}}), True),
    ("sh -c source", red({"s": {"command": "bash", "args": ["-c", ". lib/env"]}}), True),
    ("sh -c if/then", red({"s": {"command": "bash", "args": ["-c", "if true; then bin/server; fi"]}}), True),
    ("sh -ce", red({"s": {"command": "bash", "args": ["-ce", "bin/server"]}}), True),
    ("sh -c with an option before the string", red({"s": {"command": "bash", "args": ["-c", "-e", "bin/server"]}}), True),
    ("sh -c assignment is data", red({"s": {"command": "sh", "args": ["-c", "A=b/c exec " + ROOT + "/bin/server"]}}), False),
    ("env runs a relative program", red({"s": {"command": "env", "args": ["A=b/c", "bin/server"]}}), True),
    ("timeout runs a relative program", red({"s": {"command": "/usr/bin/timeout", "args": ["5", "bin/server"]}}), True),
    ("env runs an anchored program", red({"s": {"command": "env", "args": ["A=b/c", ROOT + "/bin/server"]}}), False),
    ("node bare script", red({"s": {"command": "node", "args": ["server.js"]}}), True),
    ("python bare script", red({"s": {"command": "python3", "args": ["main.py"]}}), True),
    ("bash bare script", red({"s": {"command": "bash", "args": ["start.sh"]}}), True),
    ("sh -c node bare script", red({"s": {"command": "sh", "args": ["-c", "node server.js"]}}), True),
    ("deno run bare script", red({"s": {"command": "deno", "args": ["run", "main.ts"]}}), True),
    ("uv run relative program", red({"s": {"command": "uv", "args": ["run", "./server"]}}), True),
    ("node bare name", red({"s": {"command": "node", "args": ["server"]}}), True),
    ("bare script after an option", red({"s": {"command": "node", "args": ["--enable-source-maps", "server.js"]}}), True),
    ("env runs a program on PATH", red({"s": {"command": "env", "args": ["uvx-server"]}}), False),
    ("user_config directory", red({"s": {"command": "uv", "args": ["--directory", "${user_config.p}/srv", "run", "main.py"]}}), False),
    ("user variable arg", red(node("${MY_SERVER_DIR}/x/server.js")), False),
    ("root not leading", red(node("x/" + ROOT + "/server.js")), True),
    ("misspelled variable", red(node("${CLAUDE_PLUGN_ROOT}/server.js")), True),
    ("project dir variable", red(node("${CLAUDE_PROJECT_DIR}/server.js")), True),
    ("no slash after the variable", red(node(ROOT + "server.js")), True),
    (".. after the variable", red(node(ROOT + "/../server.js")), True),
    (".mts script", red(node("x/server.mts")), True),
    ("flag and value", red(node("--port", "3000")), False),
    ("relative command", red({"s": {"command": "./bin/server"}}), True),
    ("anchored command", red({"s": {"command": ROOT + "/bin/server"}}), False),
    ("remote server", red({"s": {"type": "http", "url": "https://x.example/mcp"}}), False),
    # env
    ("NODE_OPTIONS", env({"NODE_OPTIONS": "--require ./x/evil.js"}), True),
    ("PYTHONPATH", env({"PYTHONPATH": "."}), True),
    ("anchored loader variable fails too", env({"NODE_PATH": ROOT + "/lib"}), True),
    ("loader variable in lower case", env({"Path": "bin"}), True),
    ("LD_ family", env({"LD_AUDIT": "x.so"}), True),
    ("DYLD_ family", env({"DYLD_LIBRARY_PATH": "lib"}), True),
    ("ordinary env", env({"API_KEY": "${API_KEY}", "NODE_ENV": "production", "LOG_PATH": "a/b"}), False),
    ("empty env", env({}), False),
    ("loader variable through env", red({"s": {"command": "env", "args": ["PYTHONPATH=.", "python3", "-m", "x"]}}), True),
    ("loader variable in sh -c", red({"s": {"command": "sh", "args": ["-c", "BASH_ENV=rc exec bash " + ROOT + "/s.sh"]}}), True),
    ("--env flag is not ENV", red(node(ROOT + "/s.js", "--env=prod", "path=x")), False),
    # entries that cannot be read
    ("args is a string", red({"s": {"command": "node", "args": "a/b.js"}}), True),
    ("args has a non-string item", red({"s": {"command": "node", "args": [ROOT + "/s.js", 1]}}), True),
    ("args is null", red({"s": {"command": "node", "args": None}}), True),
    ("command is a list", red({"s": {"command": ["node", "a/b.js"]}}), True),
    ("env is a list", env(["NODE_OPTIONS=x"]), True),
    ("env has a non-string value", env({"PORT": 3000}), True),
    ("no args and no env", red({"s": {"command": "server"}}), False),
    (".mcp.json is a broken link", broken_link(".mcp.json"), True),
    ("plugin.json is a broken link", broken_link(".claude-plugin/plugin.json"), True),
    ("plugin.json is not an object", bool(check(manifest=[1])[0]), True),
    # launchers
    ("npx", red(NPX), True),
    ("npx by absolute path", red({"s": {"command": "/usr/local/bin/npx", "args": ["-y", "@scope/pkg"]}}), True),
    ("npm exec", red({"s": {"command": "npm", "args": ["exec", "--yes", "pkg"]}}), True),
    ("pnpm dlx", red({"s": {"command": "pnpm", "args": ["dlx", "pkg"]}}), True),
    ("env npx", red({"s": {"command": "env", "args": ["A=1", "npx", "pkg"]}}), True),
    ("sh -c npx", red({"s": {"command": "sh", "args": ["-c", "npx -y pkg"]}}), True),
    ("npm start is not a launcher", red({"s": {"command": "npm", "args": ["start"]}}), False),
    ("known launcher warns", check(known=KNOWN, mcp={"mcpServers": NPX})[0], []),
    ("known launcher is named", len(check(known=KNOWN, mcp={"mcpServers": NPX})[1]), 1),
    ("known launcher still needs anchored paths", bool(check(known=KNOWN, mcp={"mcpServers": {
        "s": {"command": "npx", "args": ["tsx", "src/index.ts"]}}})[0]), True),
    ("stale known entry", bool(check(known=KNOWN, mcp={"mcpServers": node(ROOT + "/s.js")})[0]), True),
    # where the servers are declared
    (".mcp.json", bool(check(mcp={"mcpServers": node("server/index.js")})[0]), True),
    (".mcp.json without the wrapper", bool(check(mcp=node("server/index.js"))[0]), True),
    ("path to a file", bool(check(manifest={"mcpServers": "./m.json"}, extra={"m.json": node("a/b.js")})[0]), True),
    ("path to an anchored file", check(manifest={"mcpServers": "./m.json"}, extra={"m.json": node(ROOT + "/b.js")})[0], []),
    ("path to a missing file", bool(check(manifest={"mcpServers": "./none.json"})[0]), True),
    ("list of maps", red([node(ROOT + "/a.js"), node("a/b.js")]), True),
    ("invalid JSON", bool(check(mcp="{")[0]), True),
    ("no servers", check(manifest={"name": "p"}), ([], [])),
]

# A newline in a server name must not start a second workflow command.
with tree(manifest={"mcpServers": {"s\n::notice::forged": {"command": "node", "args": ["a/b.js"]}}}) as root:
    out = io.StringIO()
    argv, sys.argv = sys.argv, ["x", "--root", root]
    with contextlib.redirect_stdout(out):
        rc = chk.main()
    sys.argv = argv
cases += [("forged command exits 1", rc, 1), ("forged command stays on one line", len(out.getvalue().splitlines()), 1)]

fails = [f"{label}: got {got!r}, want {want!r}" for label, got, want in cases if got != want]
if fails:
    print("FAIL: " + "; ".join(fails))
    sys.exit(1)
print(f"OK: {len(cases)} cases")
