# fix-chrome-connection (scheduled task) - instructions

Local-only health check. Sends nothing anywhere; does not push to git, post to Trello, or read browser storage.

1. Run `/fix-chrome-connection:chrome-health-check`. If healthy, stop.
2. If not healthy, run `/fix-chrome-connection:fix-chrome-connection`, then re-check. Cap at 3 cycles.
3. Report the outcome in the task output. Suggestions for improving the plugin go in the report, not into the plugin's files.

## Health check protocol (scheduled sessions)

- `tabs_context_mcp` may fail in scheduled sessions (the extension pairs to a specific session); that alone is not a Chrome failure.
- `list_connected_browsers` returning `[]` can also be expected in a scheduled session.
- Liveness signal: `Control_Chrome.get_current_tab` returning valid tab data means Chrome is healthy.

## Fix flow

1. `list_connected_browsers`: `[]` + Chrome not running -> open Chrome, wait, re-check. `[]` + Chrome running -> likely account mismatch; compare the extension options page (`chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/options.html`) with the account in Claude Desktop. Mismatch -> user must re-auth (Step 6 of the fix skill); report it.
2. Reconnect URL: `https://clau.de/chrome/reconnect`
3. Pairing page: `chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/pairing.html`
4. Manual re-auth is the last resort and needs the user.
