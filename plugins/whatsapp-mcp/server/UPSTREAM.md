# Bundled WhatsApp MCP server: source and license

This folder is the Python MCP server from
[`lharries/whatsapp-mcp`](https://github.com/lharries/whatsapp-mcp), copied into
the plugin so that Claude only runs code that ships inside the plugin folder.

- **Source:** `whatsapp-mcp-server/` at upstream commit
  `7d6a06dcdce1f01dfb24f60e1030d5efba9f3b88` (2025-07-13).
- **License:** MIT, Copyright (c) 2025 Luke Harries. The upstream license text
  is in [`LICENSE`](LICENSE) next to this file, unchanged. The plugin's own
  license is `../LICENSE`.
- **Files copied unchanged:** `main.py`, `audio.py`, `pyproject.toml`,
  `uv.lock`, `.python-version`.
- **One change, in `whatsapp.py`:** upstream reads the message database at
  `../whatsapp-bridge/store/messages.db`, relative to its own file. Inside the
  plugin there is no bridge next to the server, so `MESSAGES_DB_PATH` now comes
  from the `WHATSAPP_MCP_PATH` environment variable (the bridge clone the user
  picks in the plugin's settings): `$WHATSAPP_MCP_PATH/whatsapp-bridge/store/messages.db`.
  Without the variable it falls back to the upstream path.

## How it runs

`.mcp.json` starts it with
`uv run --directory ${CLAUDE_PLUGIN_ROOT}/server --python 3.11 --frozen main.py`:

- `--frozen` installs exactly what `uv.lock` pins (with the lock's sha256
  hashes) and never re-resolves. Do not run `uv lock` here: a re-lock moves
  `mcp` past 1.6.0 and the server fails with
  `ModuleNotFoundError: No module named 'mcp.server.fastmcp'`.
- `--python 3.11` pins the interpreter. Without it, uv can pick a newer Python
  for which the pinned `pydantic-core` 2.33.0 has no wheel, and the install
  then tries to compile it from source and fails.

The Go bridge (`whatsapp-bridge`) is not bundled. It stays a user install, as
the README's Setup section describes.

## Updating

Copy the new upstream files over these, keep `uv.lock` exactly as upstream
ships it, re-apply the `whatsapp.py` change above, update the commit here, and
run `bash plugins/whatsapp-mcp/tests/bundled-server.test.sh`.
