# SOSA Governor

**Supervised, Orchestrated, Secured, Accountable — Governance for Claude Code**

A plugin that implements the SOSA methodology as a real-time governance layer for Claude Code sessions. Each MCP tool call the hooks see is classified by impact level and gets an audit line, except in the cases under [Limits](#limits). By default (report-only) a high-impact call is logged and runs; in enforce mode, which a person turns on, it is blocked.

## About the publisher

[MSApps is Certified in the Claude Partner Network.](https://claude.com/partners)

## Upgrading from 0.1.x

- **The default changed from blocking to report-only.** 0.1.x blocked a high-impact call as soon as it was installed. From 0.2.0 such a call is logged as `would_deny` and runs, until a person sets `"mode": "enforce"` in `config/mode.json`.
- **An update installs a fresh copy of the plugin.** Your changes to `config/` (the mode, the registry) and the old `audit/` files are not carried over. After each update check the mode in the SessionStart line, and set it again if you use enforce.
- **There is no trust score any more.** See [Widening is done by people](#widening-is-done-by-people).

## How It Works

### Automatic (Hooks)

The plugin installs three hooks that run automatically:

- **SessionStart** — Displays SOSA governance status and today's audit summary
- **PreToolUse** — Classifies every MCP tool call as low/medium/high impact and writes one audit line with its `decision` (exceptions: [Limits](#limits)). In **report-only** mode (the default) it never blocks: a high-impact call is logged `would_deny` and runs. In **enforce** mode such a call (sending WhatsApp messages, posting tweets, sending emails, deleting data) is **blocked** (exit 2)
- **PostToolUse** — Logs completed actions. A pure logger in both modes: it writes no state

### Mode: report-only by default

`config/mode.json` sets the mode; the one predicate that reads it is `hooks/scripts/lib/mode.sh`, sourced by all three hooks, and only an explicit enforce value enforces. SessionStart prints a warning when the file holds any value other than `enforce` or `report-only` (for example `Enforce`), because the hooks then run report-only. Enforce denies every high-impact call, including in sessions that cannot ask a human. Run report-only first, read the `would_deny` lines, and opt a host into enforce only as a human decision.

### On-Demand (Skill)

Say any of these to trigger the governance skill:

- "Run SOSA audit" — Full audit report of today's tool calls
- "Check compliance" — Evaluate against SOSA Level 1/2/3
- "Security scan" — Check for hardcoded secrets and suspicious patterns
- "Token budget report" — Review budget allocation and usage
- "Reclassify [tool] as [level]" — Change a tool's impact level

## Impact Levels

| Level | Action | Examples |
|-------|--------|----------|
| **Low** | Allowed and logged | Read Notion, search Gmail, list WhatsApp chats |
| **Medium** | Logged | Create Monday item, update Notion page, create calendar event |
| **High** | Enforce: blocked (there is no approval step). Report-only: logged `would_deny` | Send WhatsApp message, send email, post tweet, delete data |

## Limits

- **Only MCP tools are checked.** The hooks see calls whose name starts with `mcp__`. Bash commands, file edits and web fetches are not classified, logged or blocked, in either mode.
- **An unknown MCP tool is let through.** A tool that matches nothing in `config/impact-registry.json` counts as medium: it is logged and it runs, also in enforce mode. The shipped high-impact list is short: sending on WhatsApp and Zoho Mail, posting on X, and deleting an email, a tweet or a file through the servers it names. Add your own high-impact tools to the registry.
- **Registry patterns match anywhere in a tool name.** A server can pick a tool name that contains a low-impact pattern and be logged as low. A harmless tool whose name contains a high-impact pattern is treated as high. High is checked first.
- **A hook error follows the mode.** If the hook fails before it decides (a corrupt or missing registry, a registry without a usable `high` list, an audit folder it cannot write to, no `jq`, malformed input), enforce mode blocks the call and report-only mode lets it run. Either way the hook says so on stderr. A registry problem is also logged, with the level `unknown` and the reason; after the other errors the call may have no audit line.
- **A hook that is killed outright, or never starts, blocks nothing.** Claude Code blocks a call only when the hook exits with code 2, and a killed script cannot do that. A hook script file that is itself damaged is not covered either: a file cut off partway can let a call run in enforce, or block one in report-only.
- **A call can outrun the hook.** The check has a 10-second limit. A very large input on a busy machine can pass it; Claude Code then cancels the hook and does not block the call, also in enforce mode.
- **A session that can write files can change the plugin's own files.** Nothing here protects the registry, the mode file or the audit log from the agent they govern.
- **The audit log is a plain file.** It is not tamper-evident: a line that was edited or removed leaves no trace.

## Widening is done by people

No computed score widens anything here. A high-impact call is judged by two things only: `config/impact-registry.json` and `config/mode.json`. To give a tool more autonomy, a person reads the `would_deny` / `denied` lines in `audit/` and reclassifies the tool in the registry ("Reclassify [tool] as [level]").

Versions before 0.2.0 kept a per-tool trust score that let a high-impact tool through at 1.0. It is gone: a blocked call never completes, so the score could not be earned as described, and it could rise when a hook failure let a call run.

## Configuration

All config lives in `config/`:

- `impact-registry.json` — Tool-to-impact-level mapping
- `trust-state.json` — **Retired in 0.2.0.** No hook reads, writes or creates it
- `mode.json` — `report-only` (default) or `enforce`
- `budgets.json` — Token budget planning figures (monthly → weekly → daily → per-agent). The hooks never read it and nothing here enforces it; the `sosa-orchestrator` plugin reads it for its reports

## Audit Logs

**What is logged:** the time, the session id, the tool name, its impact level with the registry's reason, the decision and the mode. A second line with `event: completed` follows when the call has run.

**What is not logged:** the call's input and its result, neither values nor field names. Versions before 0.2.0 wrote the first 500 characters of the input as `input_summary`. Those older files are not changed by an update, so delete them if they hold anything private.

New log files can be read by their owner only, and the plugin's `.gitignore` keeps `audit/` out of git. Nothing rotates or deletes old files.

Daily JSONL files in `audit/` (e.g., `audit/2026-03-31.jsonl`), one compact JSON object per line (shown expanded here). `decision` is `allow`, `allow_logged`, `would_deny` (report-only) or `denied` (enforce):

```json
{
  "timestamp": "2026-03-31T14:22:00Z",
  "session_id": "abc123",
  "tool": "mcp__whatsapp__send_message",
  "impact_level": "high",
  "reason": "External communication to real people",
  "decision": "would_deny",
  "mode": "report-only"
}
```

## SOSA Methodology

Full spec: https://github.com/MSApps-Mobile/claude-plugins/blob/main/docs/SOSA.md

## License

MIT — MSApps Research, 2026
