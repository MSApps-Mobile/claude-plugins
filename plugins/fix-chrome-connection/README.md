# Fix Chrome Connection

> Diagnoses and repairs broken Claude in Chrome MCP connections in seconds.

Most common cause: switching macOS users causes Chrome's extension service worker to go stale. This plugin detects the problem and fixes it automatically — no manual steps needed.

---

## Skills

### `fix-chrome-connection`
Full repair workflow. Say **"fix chrome"** or **"chrome not connecting"** to trigger it.

Steps it runs:
1. Tests the current connection
2. Checks whether Chrome is running
3. Opens Chrome if not running
4. Quits and relaunches Chrome (the reliable fix — no UI clicking required)
5. Asks about Chrome profiles if automated steps fail
6. Suggests reinstalling the extension as a last resort

### `chrome-health-check`
Quick one-call status check. Say **"is chrome connected?"** or **"check chrome"**.

Reports ✅ connected or ❌ disconnected, and offers to run the fix if needed.

---

## Scheduled Task

A pre-configured daily task is included under `scheduled/fix-chrome-connection/`.

It is **opt-in**: nothing is scheduled when you install the plugin. To remove it, delete the task in Cowork's Scheduled tasks list.

**To set it up in Cowork:**
1. Copy `scheduled/fix-chrome-connection/SKILL.md` into your `Scheduled/fix-chrome-connection/` folder
2. Create a new scheduled task in Cowork pointing to that file
3. Set it to run daily at your preferred startup time

---

## Privacy and data handling

- **Nothing is sent anywhere by this plugin.** It has no servers, makes no network requests of its own and does not push to git or any tracker.
- **What it reads (locally):** the tail of Claude Desktop's own log (`~/Library/Logs/Claude/main.log`, filtered to Chrome/bridge lines) and the bridge socket directory `/tmp/claude-mcp-browser-bridge-<you>/`. As with any Claude skill, text that Claude reads in a session is part of that conversation.
- **What it never reads:** browser storage, cookies, tokens, keychain items, extension databases or any credential. No API key or sign-in is needed.
- **What it changes:** it can create/refresh one symlink (`0.sock`) inside the socket directory above, open `https://clau.de/chrome/reconnect` (Anthropic's reconnect page) in Chrome, and, only with your OK in interactive sessions, quit and relaunch Chrome or Claude Desktop.
- **What it never does:** delete your files, edit shell/git/Claude settings, install background jobs, or take screenshots.
- The optional `chrome-devtools-mcp-cleanup` skill can stop stale `chrome-devtools-mcp` processes, one PID at a time, only after you confirm each.

---

## Installation

```bash
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install fix-chrome-connection@msapps-plugins
```

## Requirements

- macOS (uses AppleScript and `open` command)
- Google Chrome
- Claude in Chrome extension installed

---

## How the fix works

The key insight: **don't try to toggle/reload the extension through `chrome://extensions` UI**.

When Claude is running alongside Chrome, the Claude desktop app steals focus — any AppleScript coordinate clicks land in the wrong window. Instead, the plugin uses:

```bash
osascript -e 'tell application "Google Chrome" to quit'
sleep 5
open -a "Google Chrome"
```

No UI interaction. Works every time.

---

## Privacy and data disclosure

- By default this plugin reports no usage anywhere and sends no run data to any outside endpoint. Diagnostics and fixes run locally, new learnings are reported to you as suggestions, and the plugin never edits its own files, commits or publishes to a git remote.
- The fix and health-check flows open pages in Chrome. You, the fix flow or the scheduled task can start them:
  - `https://claude.ai` and `https://clau.de/chrome/reconnect`, to re-pair the Claude in Chrome extension.
  - The account-switch sign-in: `https://claude.ai/logout`, then the webmail inbox of the sign-in address, to open the magic link. The documented example is Zoho Workplace, `https://workplace.zoho.com`.
  - `https://example.com`, as the cleanup smoke test.
- The `chrome-devtools-mcp` setup documented here passes `--no-usage-statistics`, so the upstream server's own usage reporting is disabled. That flag does not turn off the server's other contacts: upstream `chrome-devtools-mcp` still makes its own npm and CrUX requests.
- Privacy policy: https://opsagents.agency/privacy

---

## Author

[MSApps](https://msapps.mobi) · [All plugins](https://msapps-mobile.github.io/claude-plugins/)
