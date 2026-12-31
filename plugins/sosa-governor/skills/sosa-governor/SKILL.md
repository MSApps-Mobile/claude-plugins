---
name: sosa-governor
description: >
  SOSA Governor for on-demand governance audits, compliance checks, and reporting.
  Use this skill when the user says "run SOSA audit", "check compliance",
  "SOSA report", "governance status", "audit my agents", "token budget report",
  "which tools are high impact", "show audit log", "SOSA dashboard", or any
  reference to agent governance, compliance levels, or security auditing. Also
  trigger on "what did my agents do today", "how many tokens did I use", or
  "are there any security issues".
metadata:
  version: "0.2.0"
---

# SOSA Governor — On-Demand Audit & Reporting

This skill provides manual governance operations: reporting, configuration,
and manual overrides.

**Is it running on this host? Measure it, never assume it.**
Whether the hooks run is a per-host fact. A session where they are installed
starts with the SessionStart line `SOSA Governor is active, mode: <mode>`;
`claude plugin list` names `sosa-governor` there. Without that line, nothing
classifies calls in real time and nothing blocks one: a "SOSA check" is then only
this skill being read.

**When the hooks run:** each MCP call gets one audit line in `audit/` with its
impact level, `decision` and `mode`, except in the cases the plugin README lists
under Limits. The mode comes from
`${CLAUDE_PLUGIN_DATA}/mode.json` when a person chose one there, and otherwise
from the shipped `config/mode.json`; both rules are defined once, in `hooks/scripts/lib/mode.sh`, and what
each mode does with a high-impact call is in `hooks/scripts/classify-and-gate.sh`
(report-only, the shipped default, logs `would_deny` and never blocks). A hook
error, such as a missing registry file, follows the mode: report-only lets the
call run, enforce blocks it.
Choosing enforce for a host is a human decision. When the user asks for a mode in
their own words, write `{"mode": "enforce"}` or `{"mode": "report-only"}` to
`${CLAUDE_PLUGIN_DATA}/mode.json`, which updates keep, and read it back. That path
is filled in when this skill loads. It is not a variable in Bash commands, so
write the full path. If you see a `$` in it here, take the path from the message
at session start. Never
lower the mode to get past a block.

## Audit Report

When the user asks for a SOSA audit or governance report:

1. Read the audit log at `${CLAUDE_PLUGIN_ROOT}/audit/` for today's date (YYYY-MM-DD.jsonl)
2. Parse each line as JSON — fields: timestamp, session_id, tool, impact_level, reason, decision
3. Summarize:
   - Total tool calls today
   - Breakdown by impact level (low / medium / high)
   - Denied actions (`denied`, enforce mode) and `would_deny` actions (report-only)
   - Most active tools
   - Sessions with the most activity
4. Present as a clear table

## Per-Tool Trust Auto-Allow (Retired)

The per-tool `trust-state.json` auto-allow was retired in version 0.2.0.
`classify-and-gate.sh` and `audit-post-tool.sh` no longer read or update `trust-state.json`, and a computed score
never widens tool permissions or auto-approves high-impact calls.

## Impact Registry

When the user asks which tools are classified at what level:

1. Read `${CLAUDE_PLUGIN_ROOT}/config/impact-registry.json`
2. Display the three tiers (high, medium, low) with tools and reasons
3. The user can request reclassification — edit the registry JSON accordingly
4. Default level for unregistered MCP tools: medium

## Token Budget Status

When the user asks about token budgets:

1. Read `${CLAUDE_PLUGIN_ROOT}/config/budgets.json`
2. Say that these are planning figures: the hooks never read this file and never block or slow a call because of it
3. Show the budget hierarchy: monthly → weekly → daily → per-category
4. Compare against today's audit log to estimate actual usage
5. Flag categories approaching their daily figure (>80%)

## Compliance Check

When the user asks to check SOSA compliance:

Evaluate the current setup against SOSA levels:

**Level 1 — Basic:**
- [ ] Impact registry exists and has entries
- [ ] No hardcoded secrets in skill files
- [ ] Pinned dependencies

**Level 2 — Standard:**
- [ ] Level 1 + audit logging active (check for today's audit file)
- [ ] Token budget config exists (`budgets.json` is a planning figure; nothing enforces it)
- [ ] A person has reviewed which tools are high impact in `config/impact-registry.json`

**Level 3 — Full:**
- [ ] Level 2 + PreToolUse hooks active in enforce mode (report-only, the shipped default, blocks nothing and does not meet this)
- [ ] Plan → Act → Verify → Optimize loop documented
- [ ] Every change that gives a tool more autonomy is made by a person in the registry and kept in version history (the hooks compute no trust score)
- [ ] Cross-session audit capability

Report which level is currently achieved and what's missing for the next level.

## Security Scan

When the user asks for a security check:

1. Use Grep to scan all SKILL.md files for patterns matching API keys, tokens, passwords:
   - Patterns: `sk-`, `api_key`, `token.*=.*[A-Za-z0-9]{20}`, `password`, `secret`
2. Check if any MCP configs have hardcoded credentials (vs environment variables)
3. Review recent audit logs for unusual patterns:
   - A tool `denied` in enforce mode that ran later: find out who changed the registry or the mode, and why
   - Burst of high-impact actions in short timeframe
   - Tools called from sessions that don't normally use them
4. Report findings with severity ratings

## Modifying the Registry

When the user wants to change an impact classification:

1. Read the current registry
2. Move the tool entry between the high/medium/low arrays
3. Write the updated registry back
4. Confirm the change and note that it takes effect immediately (next tool call)
