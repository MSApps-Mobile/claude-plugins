# bundled-server.test.sh: the WhatsApp MCP server ships inside the plugin and
# starts from a clean copy of it (card hHcdDRKH).
#
# Run: bash plugins/whatsapp-mcp/tests/bundled-server.test.sh
#
# Static leg (always runs):
#   - .mcp.json runs only files under ${CLAUDE_PLUGIN_ROOT}; no arg names
#     user_config or an absolute path.
#   - the launcher is `uv run ... --frozen` (or --locked).
#   - server/uv.lock is present and byte-identical to upstream 7d6a06d.
#   - server/LICENSE (upstream MIT) and server/UPSTREAM.md are present.
# Live leg: copies the plugin to a temp folder (no .venv), starts the server
# with the exact args from .mcp.json, sends initialize + tools/list, then calls
# list_chats against a fixture messages.db found through WHATSAPP_MCP_PATH.
# Without uv on PATH it installs a pinned uv into a temp venv when CI is set,
# and prints SKIP otherwise. Every server read has a hard deadline: the server
# does not exit when stdin closes, so the driver kills it.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 - "$PLUGIN" <<'PYEOF'
import hashlib, json, os, sys

plugin = sys.argv[1]
fail = []
cfg = json.load(open(os.path.join(plugin, ".mcp.json")))
servers = cfg.get("mcpServers", {})
if list(servers) != ["whatsapp"]:
    fail.append(f"expected one server 'whatsapp', got {list(servers)}")
srv = servers.get("whatsapp", {})
args = srv.get("args", [])
if srv.get("command") != "uv":
    fail.append(f"command is {srv.get('command')!r}, expected 'uv'")
for a in args:
    if "user_config" in a:
        fail.append(f"arg {a!r} names user_config: code must come from the plugin")
    if a.startswith("/") or a.startswith("~"):
        fail.append(f"arg {a!r} is an absolute path outside the plugin")
if "--directory" not in args:
    fail.append("no --directory arg")
else:
    d = args[args.index("--directory") + 1]
    if not d.startswith("${CLAUDE_PLUGIN_ROOT}/"):
        fail.append(f"--directory {d!r} is not under ${{CLAUDE_PLUGIN_ROOT}}")
    elif not os.path.isdir(d.replace("${CLAUDE_PLUGIN_ROOT}", plugin)):
        fail.append(f"--directory {d!r} does not exist in the plugin")
if not ({"--frozen", "--locked"} & set(args)):
    fail.append("launcher has neither --frozen nor --locked")
if not args or args[0] != "run":
    fail.append(f"first arg is {args[:1]}, expected 'run'")
if "main.py" not in args:
    fail.append("main.py is not the entry point")
for k, v in srv.get("env", {}).items():
    if k != "WHATSAPP_MCP_PATH":
        fail.append(f"unexpected env {k}")

server = os.path.join(plugin, "server")
for f in ("main.py", "whatsapp.py", "audio.py", "pyproject.toml", "uv.lock", "LICENSE", "UPSTREAM.md"):
    if not os.path.isfile(os.path.join(server, f)):
        fail.append(f"server/{f} missing")
UPSTREAM_LOCK_SHA256 = "d56a43d4ed379e35af6042c1837472faffe5ba8b36472b54f5d89f80e85e9db3"
lock = os.path.join(server, "uv.lock")
if os.path.isfile(lock):
    got = hashlib.sha256(open(lock, "rb").read()).hexdigest()
    if got != UPSTREAM_LOCK_SHA256:
        fail.append(f"server/uv.lock sha256 {got} != upstream {UPSTREAM_LOCK_SHA256} (do not re-lock)")
lic = os.path.join(server, "LICENSE")
if os.path.isfile(lic):
    t = open(lic).read()
    if "MIT License" not in t or "Luke Harries" not in t:
        fail.append("server/LICENSE is not the upstream MIT license")
up = os.path.join(server, "UPSTREAM.md")
if os.path.isfile(up) and "7d6a06dcdce1f01dfb24f60e1030d5efba9f3b88" not in open(up).read():
    fail.append("server/UPSTREAM.md does not record the upstream commit")

if fail:
    for f in fail:
        print("FAIL static:", f)
    sys.exit(1)
print("PASS static: launcher runs ${CLAUDE_PLUGIN_ROOT}/server with", " ".join(args))
PYEOF

UV="$(command -v uv || true)"
if [[ -z "$UV" ]]; then
  if [[ -n "${CI:-}" ]]; then
    python3 -m venv "$WORK/uvenv"
    "$WORK/uvenv/bin/python" -m pip install --quiet "uv==0.11.1"
    UV="$WORK/uvenv/bin/uv"
  else
    echo "SKIP live: uv is not on PATH (brew install uv to run it)"
    exit 0
  fi
fi
echo "uv: $("$UV" --version)"

# A clean install: a fresh copy of the plugin with no .venv in it.
cp -R "$PLUGIN" "$WORK/plugin"
rm -rf "$WORK/plugin/server/.venv"

# Fixture bridge clone: only the store the server reads.
mkdir -p "$WORK/bridge/whatsapp-bridge/store"
python3 - "$WORK/bridge/whatsapp-bridge/store/messages.db" <<'PYEOF'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1])
c.executescript("""
CREATE TABLE chats (jid TEXT PRIMARY KEY, name TEXT, last_message_time TIMESTAMP);
CREATE TABLE messages (id TEXT, chat_jid TEXT, sender TEXT, content TEXT, timestamp TIMESTAMP,
  is_from_me BOOLEAN, media_type TEXT, filename TEXT, url TEXT, media_key BLOB,
  file_sha256 BLOB, file_enc_sha256 BLOB, file_length INTEGER,
  PRIMARY KEY (id, chat_jid));
INSERT INTO chats VALUES ('100000000@s.whatsapp.net', 'Fixture Chat hHcdDRKH', '2026-12-24 05:00:00+00:00');
INSERT INTO messages (id, chat_jid, sender, content, timestamp, is_from_me)
  VALUES ('m1', '100000000@s.whatsapp.net', '100000000', 'fixture hello', '2026-12-24 05:00:00+00:00', 0);
""")
c.commit()
PYEOF

# UV_NO_CONFIG: a user-level uv.toml on this host must not shape the run.
UV_NO_CONFIG=1 python3 - "$UV" "$WORK/plugin" "$WORK/bridge" "$WORK/server.stderr" <<'PYEOF'
import json, os, select, signal, subprocess, sys, time

uv, root, bridge, errpath = sys.argv[1:5]
srv = json.load(open(os.path.join(root, ".mcp.json")))["mcpServers"]["whatsapp"]
sub = lambda s: s.replace("${CLAUDE_PLUGIN_ROOT}", root).replace("${user_config.whatsapp_mcp_path}", bridge)
args = [sub(a) for a in srv["args"]]
env = dict(os.environ)
env.update({k: sub(v) for k, v in srv.get("env", {}).items()})
print("launch:", "uv", " ".join(srv["args"]))
# uv runs the server as a child and does not pass SIGKILL on, and the server does not
# exit when stdin closes: start it in its own process group and kill the whole group.
errf = open(errpath, "wb")
p = subprocess.Popen([uv] + args, cwd=os.path.expanduser("~"), env=env, start_new_session=True,
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errf)

def send(m):
    p.stdin.write((json.dumps(m) + "\n").encode()); p.stdin.flush()

buf = b""
def read_id(want, deadline):
    global buf
    while time.time() < deadline:
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            if not line.strip():
                continue
            try:
                m = json.loads(line)
            except ValueError:
                raise SystemExit(f"FAIL live: non-JSON on stdout: {line[:200]!r}")
            if m.get("id") == want:
                return m
        r, _, _ = select.select([p.stdout], [], [], 1.0)
        if r:
            chunk = os.read(p.stdout.fileno(), 65536)
            if not chunk:
                break
            buf += chunk
        if p.poll() is not None and not buf:
            break
    return None

rc = 1
try:
    # The first start installs Python 3.11 and the locked packages: allow 6 minutes.
    send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "0"}}})
    init = read_id(1, time.time() + 360)
    if not init or "result" not in init:
        raise SystemExit(f"FAIL live: no initialize result: {init}")
    print("initialize:", init["result"].get("serverInfo"))
    send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    tl = read_id(2, time.time() + 60)
    names = [t["name"] for t in (tl or {}).get("result", {}).get("tools", [])]
    print(f"tools/list: {len(names)} tools:", ", ".join(names))
    need = {"search_contacts", "list_messages", "list_chats", "get_chat", "send_message", "send_file", "download_media"}
    missing = need - set(names)
    if missing:
        raise SystemExit(f"FAIL live: tools missing: {sorted(missing)}")
    send({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
          "params": {"name": "list_chats", "arguments": {"limit": 5}}})
    lc = read_id(3, time.time() + 60)
    text = json.dumps((lc or {}).get("result", {}))
    if "Fixture Chat hHcdDRKH" not in text:
        raise SystemExit(f"FAIL live: list_chats did not read the fixture DB via WHATSAPP_MCP_PATH: {text[:300]}")
    print("list_chats: read the fixture chat from $WHATSAPP_MCP_PATH/whatsapp-bridge/store/messages.db")
    print("PASS live")
    rc = 0
except SystemExit as e:
    print(e)
finally:
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    try:
        p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
    errf.close()
    err = open(errpath, "rb").read().decode(errors="replace")
    if rc:
        print("server stderr (tail):\n" + "\n".join(err.splitlines()[-25:]))
sys.exit(rc)
PYEOF
