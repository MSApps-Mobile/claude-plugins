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

- **Bundled code:** none. The plugin is instructions only: two `SKILL.md` files and one reference file, plus this README, the license, the icon and `plugin.json`. It ships no scripts, hooks, `.mcp.json`, install steps, binaries or dependencies.
- **Commands:** none. The instructions contain no shell or git commands, and they tell Claude not to commit, push or open a pull request.
- **Network:** the plugin makes no network calls of its own and has no telemetry. Nothing is sent to MSApps. The only outside service it can write to is Notion, through your own connector, after you agree and name the parent page.
- **Reads:** the skills, plugins, connector list, scheduled tasks and usage data in the scope you name. It reads a session transcript only when you ask it to review that one.
- **Writes:** the report stays in the conversation. It saves a file (`token-audit-YYYY-MM-DD.md`) or a Notion page, or changes a skill or scheduled task, only after you agree.

As with any Claude skill, text that Claude reads in a session is part of that conversation.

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
