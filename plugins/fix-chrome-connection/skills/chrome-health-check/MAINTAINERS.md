# chrome-health-check - notes

Local-only. No git pushes, no Trello logging, no reading of browser storage or credentials.

- Liveness: `tabs_context_mcp(createIfEmpty:false)`; in scheduled sessions fall back to `Control_Chrome.get_current_tab`.
- Fix flow: reconnect URL `https://clau.de/chrome/reconnect`, pairing page `chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/pairing.html`, then manual re-auth (user action) as last resort.
- Account mismatch check: compare the email on the extension options page with the account in Claude Desktop settings.
