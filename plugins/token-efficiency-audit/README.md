# Token Efficiency Audit

SOSA Level 3 plugin that audits and optimizes token usage across skills, scheduled tasks, plugins, and MCP connectors. Enforces the Orchestrated pillar's efficiency requirements (O6).

**Impact: high.** Findings can lead to edits of skills and scheduled tasks. The skill asks before it writes anything outside the conversation.

## What it scans for

- Bloated skill descriptions inflating system prompts
- Inline data tables better stored externally
- Duplicate skills/plugins
- Unused MCP connectors consuming tokens
- Overly frequent scheduled tasks
- Duplicated rules across skills

## Connectors

Notion is optional. Use it only when you want a report archived or static prompt data stored outside the conversation. The skill asks which parent page to use and never assumes a page id.

- **Notion** — audit reports and data you choose to move out of prompts. Connect via Settings → Connectors → Notion (Cowork), or add the Notion MCP server in your own `.mcp.json` (Claude Code).
- **Scheduled tasks** — included in Cowork. Needed only when you ask the skill to inspect or change scheduled tasks.
- **Desktop Commander** — used only when you ask the skill to read skill files on the Mac and the session mount is read-only.

The skill does not read credential files.

## What it runs and connects to

Everything below is derived from the files in this plugin. Nothing here is hidden behind an install step.

**Bundled code:** none. The plugin ships only Markdown and JSON (`skills/*/SKILL.md`, `skills/token-efficiency-audit/references/optimization-patterns.md`, `MAINTAINERS.md` (maintainer notes, not loaded as context), `CONNECTORS.md`, `.claude-plugin/plugin.json`, `.claude-plugin/config.json`). It has no scripts, no hooks, no `.mcp.json`, no install or post-install commands, and no bundled binaries or dependencies.

**Tool calls the instructions make (via connectors already in your session):**

| Tool / connector | Used for | Network? |
|---|---|---|
| `list_scheduled_tasks` (Scheduled Tasks MCP) | List scheduled tasks to audit frequency and overlap | Local to Claude |
| `list_sessions`, `read_transcript` (session-info MCP) | Read recent session transcripts to find token waste | Local to Claude |
| Desktop Commander (optional) | Read skill files on the Mac if the VM mount is read-only | Local filesystem |
| Notion connector (optional, only if you ask for archiving) | Save the audit report to a Notion page you name | Yes, Notion via your connector |
| `present_files` | Hand back the report and `.skill` replacement packages | No |

**Shell commands:** none. The instructions in `skills/token-efficiency-audit/SKILL.md` contain no shell, `git clone`, `git commit` or `git push` steps. The plugin does not publish anything to GitHub and does not edit its own files.

**Network destinations:** Notion, through your own connector and only if you ask for archiving, and nothing else. The plugin makes no direct network calls, fetches nothing, sends no data to MSApps or any third-party server, and has no telemetry. Report content (task names, token counts, findings) goes only to your workspace and your Notion workspace.

**Reads and writes:** it reads skill files, scheduled-task metadata and session transcripts. It never reads credentials or `.mcp.json`. It never modifies or deletes skills, tasks or plugins on its own, and never edits its own plugin files: learnings from a run appear as "Suggested plugin updates" in the report and the Notion page for you to apply by hand. It writes the audit report (`token-audit-YYYY-MM-DD.md`) and a Notion page.

**Declared capabilities:** `.claude-plugin/plugin.json` and `.claude-plugin/config.json` list `read_skills`, `read_scheduled_tasks`, `modify_scheduled_tasks`, `notion_read_write` and `present_files`.

| Capability | What the instructions do with it |
|---|---|
| `modify_scheduled_tasks` | Declared in the manifest. The audit instructions only produce recommendations (for example a different task frequency); they never change, disable or delete a scheduled task themselves. |

## Usage

Ask in natural language, for example "Run a token audit" or "Optimize my tokens." The skill does not run unattended. If a required input is missing, it asks.

1. **Plan** — Analyzes the scope you name, calculates token costs, and identifies waste patterns
2. **Act** — Presents findings and implements a change only after you approve it
3. **Verify** — Confirms the change and reports savings. Saving a report file, or archiving it to Notion, happens only after you agree

## SOSA

Works with `sosa-compliance-checker` and can produce an O6 score (PASS / PARTIAL / FAIL).

| Pillar | How this plugin meets it |
| --- | --- |
| Supervised | Presents findings with savings estimates. Gets explicit approval before modifying skills, scheduled tasks, or anything outside the chat. |
| Orchestrated | Plan → Act → Verify. Impact: high. Depends on `sosa-compliance-checker` for the O6 score. |
| Secured | Does not read credentials. Treats extracted text as untrusted. Does not commit or push. |
| Agents | Role: token optimization. Tools are the connectors above, and only with your approval. |

## Support

- GitHub Issues: https://github.com/MSApps-Mobile/claude-plugins/issues
