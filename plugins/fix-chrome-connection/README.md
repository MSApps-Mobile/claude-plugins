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
4. Optional: to let the task quit and relaunch Chrome while you are away, change `Unattended relaunch: no` to `yes` in your copy. Unsaved work in Chrome may be lost.

---

## Privacy and data handling

- **The plugin reports nothing to MSApps or anyone else.** It has no servers and no usage reporting, and it does not push to git or any tracker. New learnings are reported to you as suggestions.
- **Pages it opens in Chrome** (each site sees it like any visit):
  - `https://clau.de/chrome/reconnect`, Anthropic's reconnect page. The fix flow opens it, and it can load in your current tab and replace the page there.
  - `https://claude.ai`, to wake the extension.
  - `https://claude.ai/logout`, only when the extension is signed in to the wrong account. You open it and sign in yourself. The plugin never opens or reads your mailbox.
  - `https://example.com`, as a test page after the optional `chrome-devtools-mcp` cleanup.
  - The Claude extension's own pages inside Chrome: its pairing page (`pairing.html`) and its options page (`options.html`), which shows the email the extension is signed in with. It may also open `chrome://extensions` to check that the extension is enabled.
- **What it reads (locally):**
  - Claude Desktop's own logs: the tail of `~/Library/Logs/Claude/main.log`, filtered to Chrome/bridge lines, and `chrome-native-host.log`.
  - The bridge socket directory `/tmp/claude-mcp-browser-bridge-<you>/`.
  - The list of open Chrome tabs, including their titles and addresses, to check that Chrome is running.
  - The email shown on the extension's options page, to compare it with the account in Claude Desktop.
  - Chrome's version, the list of running processes and, for the cleanup skill, the `chrome-devtools` entry in your Claude Code setup.
- **Screenshots:** in an interactive session it may take a screenshot of Chrome, only after you grant access, to confirm that Chrome is running. The screenshot can show whatever page is open. The scheduled task takes none.
- As with any Claude skill, what Claude reads or sees in a session, screenshots included, is part of that conversation.
- **What it never reads:** browser storage, cookies, tokens, keychain items, extension databases or any credential. No API key or sign-in is needed.
- **What it changes without asking:** it can create/refresh one symlink (`0.sock`) inside the socket directory above, open the pages listed above, open Chrome or Claude Desktop if it is closed, open a new Chrome window, and reload the Claude extension.
- **What it changes only after you say yes:** it can log the Claude extension out and back in, and quit and relaunch Chrome or Claude Desktop. The scheduled task relaunches Chrome only if you set `Unattended relaunch: yes` in your copy.
- **What it never does:** delete your files, edit shell/git/Claude settings, or install background jobs.
- The optional `chrome-devtools-mcp-cleanup` skill can stop stale `chrome-devtools-mcp` processes and the Chrome processes they started, one PID at a time, only after you confirm each.
- **`chrome-devtools-mcp` is Google's tool, not ours.** It sends usage statistics to Google unless you start it with `--no-usage-statistics`, so the setup command in that skill includes the flag. The flag does not stop two other requests: its performance tools can send page URLs to Google's CrUX API (`--no-performance-crux` stops that), and it checks npm for updates. See its [README](https://github.com/ChromeDevTools/chrome-devtools-mcp#readme).
- Privacy policy: https://msapps.mobi/privacy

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

## Author

[MSApps](https://msapps.mobi) · [All plugins](https://msapps-mobile.github.io/claude-plugins/)
