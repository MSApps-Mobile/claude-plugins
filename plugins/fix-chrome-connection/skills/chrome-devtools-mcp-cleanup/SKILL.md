---
name: chrome-devtools-mcp-cleanup
description: Diagnose + clean up the recurring chrome-devtools-mcp wedge — multiple stale `chrome-devtools-mcp@latest` parent processes colliding on the shared `~/.cache/chrome-devtools-mcp/chrome-profile` directory. Use when state-changing tools (new_page, navigate_page, select_page, take_snapshot) error with "The browser is already running for /Users/.../chrome-profile. Use --isolated to run multiple browser instances." while `list_pages` still works. 
---

# chrome-devtools-mcp wedge cleanup

> **Different server from Claude-in-Chrome.** This is for `chrome-devtools-mcp`
> (DevTools Protocol; tools `new_page`, `take_snapshot`, `navigate_page`,
> `evaluate_script`, `lighthouse_audit`). Not the Claude-in-Chrome extension
> (`mcp__Claude_in_Chrome__*`). Both can be down independently — see the
> sibling `/fix-chrome-connection` skill for the extension.

## Symptom

`list_pages` works (read-only) but every state-changing tool errors with:

> The browser is already running for <home>/.cache/chrome-devtools-mcp/chrome-profile. Use --isolated to run multiple browser instances.

Root cause: ≥2 concurrent `chrome-devtools-mcp@latest` parents, each spawning Chromium pinned to the shared profile dir. The Chrome that the *current* MCP tries to start collides with one started by a stale MCP parent from an earlier session.

The permanent fix is configuration: run chrome-devtools-mcp with `--isolated` so each session gets its own profile. This skill is the one-time cleanup for hosts where stale parents accumulated *before* that fix.

## When to invoke

Use deliberately — **NOT** from a scheduled-task runner. Killing processes on a shared Mac is destructive; the user must opt in.

Trigger phrases: "fix chrome-devtools-mcp", "chrome-devtools wedged", "browser is already running for chrome-profile", "stale chrome-devtools parents", "card #223 cleanup".

## Diagnosis

```bash
# 1. List all chrome-devtools-mcp parent processes
ps -eo pid,etime,command | awk '/chrome-devtools-mcp@latest/ && !/awk/'

# 2. List Chromium children spawned by them (pinned to chrome-profile)
ps -eo pid,ppid,etime,command \
  | awk '/chrome-devtools-mcp\/chrome-profile/ && !/awk/'

# 3. Show the lock file holder
ls -la ~/.cache/chrome-devtools-mcp/chrome-profile/SingletonLock 2>/dev/null
```

If only ONE parent shows up: the wedge is unrelated to staleness. Check the server's args with `claude mcp get chrome-devtools` (this skill does not read `~/.claude.json` directly, since it can contain secrets). It should list `--isolated`. If missing, tell the user to add it themselves (`claude mcp remove` then `claude mcp add ... -- npx chrome-devtools-mcp@latest --isolated --no-usage-statistics`) and restart Claude Code.

## Cleanup — only when ≥2 parents found

```bash
# Identify orphaned parents — those whose ppid is 1 (init) or whose parent
# is a long-dead Claude session (stat of /proc/<ppid> equivalent on macOS:
# we just check if the ppid resolves to a live `claude` process).
ps -eo pid,ppid,etime,command | awk '/chrome-devtools-mcp@latest/ && !/awk/' \
  | while read pid ppid etime cmd; do
      parent_alive=$(ps -p "$ppid" -o command= 2>/dev/null | grep -c claude || true)
      printf "%s\tppid=%s\tparent_alive=%s\tetime=%s\n" "$pid" "$ppid" "$parent_alive" "$etime"
    done
```

Identify the parent **owned by the current session** (its ppid corresponds to your active Claude Code process — `pgrep -f "claude.*-l" | head` or check the session you're running in). Keep that one. The others, whose own parent is dead or is not Claude, are the orphans.

List each orphan's Chrome processes **before** stopping the orphan. Once it is gone, they can no longer be traced back to it:

```bash
# Read-only. Replace <ORPHAN_PID>.
descendants() { for c in $(pgrep -P "$1"); do echo "$c"; descendants "$c"; done; }
descendants <ORPHAN_PID> | while read -r p; do ps -o pid=,ppid=,command= -p "$p"; done \
  | grep 'chrome-devtools-mcp/chrome-profile' | grep -v -- '--type='
```

A process from diagnosis step 2 with ppid 1 and no `--type=` is left over from a parent that is already gone. Add it to the list too.

**Show the user the full PID list, the orphans and their Chrome processes, and get an explicit OK for each PID.** Stop only the PIDs they approved:

```bash
# Replace <ORPHAN_PID> with one approved orphan.
kill -TERM <ORPHAN_PID>            # graceful
sleep 2
kill -KILL <ORPHAN_PID> 2>/dev/null # if it's still around

# Then each approved Chrome process that is still running, one at a time.
# The check guards against a PID that now belongs to something else.
ps -o command= -p <CHROME_PID> | grep -q 'chrome-devtools-mcp/chrome-profile' && kill -TERM <CHROME_PID>
```

Don't `pkill -f 'chrome-devtools-mcp/chrome-profile'`: it stops every match, including Chrome processes the user did not approve.

Don't `pkill -f chrome-devtools-mcp@latest` blindly — that nukes your active session's parent too.

## Verify

```bash
# 1. Only ONE parent should remain (the active session's).
ps -eo pid,ppid,etime,command | awk '/chrome-devtools-mcp@latest/ && !/awk/' | wc -l

# 2. Lock file should be either gone or owned by the surviving parent.
ls -la ~/.cache/chrome-devtools-mcp/chrome-profile/SingletonLock 2>/dev/null

# 3. From your active Claude Code session, smoke-test:
#    list_pages         → should still work
#    new_page("https://example.com")  → should succeed without "browser already running"
#    take_snapshot      → should succeed
```

## After cleanup — confirm the permanent fix is in place

Run `claude mcp get chrome-devtools` and confirm the args include `--isolated`. They should also include `--no-usage-statistics`, which opts out of the usage reporting to Google that is [on by default upstream](https://github.com/ChromeDevTools/chrome-devtools-mcp#readme). With `--isolated`, each session gets its own Chromium profile directory under a tmp path, so there are no more SingletonLock collisions even with multiple Claude Code windows open.

## Why we chose --isolated over per-PID userDataDir

`--isolated` is the upstream-blessed flag and is one line of config. Per-PID (`--userDataDir /tmp/chrome-devtools-mcp-${PID}`) requires shell expansion that `claude mcp` doesn't do, and accumulates orphan profile dirs that need their own cleanup pass. The `--isolated` flag handles cleanup automatically when the parent exits.

## Don't

- Don't run this cleanup from a scheduled-task runner. Process-killing is destructive on a shared Mac; the user must opt in.
- Don't `rm -rf ~/.cache/chrome-devtools-mcp/chrome-profile/` while a session is active — corrupts the running Chromium's state.
- Don't `pkill -f chrome-devtools-mcp@latest` blindly — kills your active session's parent too.
- Don't stop Chrome processes by pattern (`pkill -f`). Stop only the PIDs the user approved.

## Refs

- Sibling skill (Claude-in-Chrome extension): `/fix-chrome-connection`
