---
name: chrome-health-check
description: >
  Quickly checks whether the Claude in Chrome MCP connection is working and reports the status.
  Use when the user says "is chrome connected?", "check chrome", "chrome status", "test chrome
  connection", "is the chrome extension working?", or any variation of wanting to know if Chrome
  is reachable before starting browser-based work. Also use proactively before running Chrome
  automation tasks if there's any doubt the connection is live.
---

# Chrome Connection Health Check

Run a quick connection test. If broken, diagnose the root cause and fix it.

---

## Step 1: Test the connection

Call `tabs_context_mcp` with `createIfEmpty: false`.

**If successful** (returns tab info or "no tab group exists"):
→ Report: "✅ Chrome is connected and ready." Stop here.

**If it returns "No Chrome extension connected after discovery":**
→ Report: "❌ Chrome extension not connected — diagnosing now…"
→ Before assuming Chrome is closed, run Step 1b to distinguish "Chrome closed" from "extension not paired".
→ Then proceed to Step 2.

---

## Step 1b: Distinguish closed vs. unpaired Chrome

Even when `tabs_context_mcp` fails, Chrome may be running — the extension just isn't paired to this session. Run these two checks before escalating.

### Check A: Control_Chrome tab list
Call `mcp__Control_Chrome__list_tabs` (no args needed).

- **Returns a list of tabs** → Chrome IS running. The extension is simply not paired to this session. Tell the user: "Chrome is open but the Claude extension isn't connected — please click the Claude extension icon in your Chrome toolbar and hit **Connect**." Stop here unless they need more help.
- **Returns error or empty** → Chrome may actually be closed → proceed to Step 2.

> ⚠️ **Important (observed 2026-05-03):** `Control_Chrome.list_tabs` and `open_url` succeed even with no Claude-in-Chrome connection. However, `get_page_content` and `execute_javascript` will still fail with "Google Chrome is not running." This is a known limitation of Control_Chrome's DOM layer — it does NOT mean Chrome is closed. Trust `list_tabs` for the liveness check.

### Check B: Computer-use screenshot (visual backup)
Interactive sessions only, and only if the user grants access. Never in a scheduled task.

If computer-use is available, call `mcp__computer-use__request_access` for Google Chrome, then take a screenshot. Chrome will be granted as **read-tier** (visible but not clickable). A screenshot showing the Chrome window with tabs confirms Chrome is running regardless of tool errors.

> Chrome is always read-only via computer-use (tier "read") — you can see the screen but cannot click or type. For actual browser interaction, the Claude-in-Chrome extension must be connected.

---

## Step 2: Diagnose — Account Mismatch (most common cause)

The #1 root cause is an **account mismatch** between the Desktop App and the Chrome extension. The bridge WebSocket is namespaced per user UUID — if the two sides use different accounts, they can never find each other.

### Check Desktop App account

Open Claude Desktop -> Settings and note the account email shown there. (This skill does not read Claude Desktop's local storage files.)

You can also check the bridge URL in the Desktop log, which is a local read only:
```bash
grep "Connecting to bridge" ~/Library/Logs/Claude/main.log | tail -3
```

### Check extension account

Navigate to: `chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/options.html`

The top-right shows the logged-in email. Compare it with the Desktop App account.

**If they match** → accounts are correct, skip to Step 3b.
**If they differ** → account mismatch confirmed → go to Step 3a.

---

## Step 3a: Fix Account Mismatch

### 3a-1: Log out the extension
**Ask the user first and wait for their OK.** Logging out disconnects the extension until it is logged in again. If they say no, stop here and report the account mismatch.

Then, on the extension options page (`chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/options.html`), click **"Log out"**.

### 3a-2: Switch the Claude.ai browser session to the correct account

Tell the user to do this themselves:

1. Navigate to `https://claude.ai/logout`
2. Sign back in to claude.ai with the **same account as Claude Desktop** (the user completes any email magic link or password step themselves; this skill never opens or reads the user's mailbox)

### 3a-3: Re-authenticate the extension
After Claude.ai is signed in with the correct account:
- Reload `chrome-extension://fcoeoabgfenejglbffodgkkbkcdhcgfn/options.html`
- Click **"Log in"** — the extension OAuth uses the active Claude.ai session automatically
- Confirm the options page now shows the correct email in the top-right

### 3a-4: Restart the Claude Desktop App

Ask the user first (quitting the app interrupts open sessions).

`discoverAndSelectExtension()` runs once at startup and sets `discoveryComplete=true`. Every subsequent tool call throws the error permanently until the app restarts.

```bash
osascript -e 'quit app "Claude"'
sleep 3
open -a Claude
sleep 5
```

Then retest with `tabs_context_mcp`.

---

## Step 3b: Other fixes (non-account-mismatch)

If accounts match but still broken:

**Extension not installed/enabled:**
- Go to `chrome://extensions/` → confirm `fcoeoabgfenejglbffodgkkbkcdhcgfn` is enabled

**Extension token expired:**
- Ask the user first and wait for their OK (logging out disconnects the extension until it is logged in again). Then log out and back in on the extension options page.

**Bridge WebSocket down or Chrome not focused** (ask the user before quitting either app; unsaved work may be lost):
```bash
osascript -e 'quit app "Google Chrome"'
sleep 2
open -a "Google Chrome"
sleep 3
osascript -e 'quit app "Claude"'
sleep 2
open -a Claude
```

---

## Root Cause Summary

The most common cause is an account switch: the Desktop App and the Chrome extension are signed in as different Claude accounts. The bridge WebSocket is namespaced per user, so the two sides never find each other and discovery stays permanently stuck. Fix: sign the extension out (with the user's OK), have the user sign claude.ai in with the Desktop account, sign the extension back in, then restart the Desktop App (with the user's OK).
