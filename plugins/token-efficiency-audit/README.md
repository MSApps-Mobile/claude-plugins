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

## Usage

```
/token-efficiency-audit:audit [scope: skill, task, plugin, project]

# Examples:
/token-efficiency-audit:audit
/token-efficiency-audit:audit plugins/cowork-mem

/token-efficiency-audit:expert-review <prompt, skill, or agent fleet to review>

# Examples:
/token-efficiency-audit:expert-review skills/my-skill/SKILL.md
/token-efficiency-audit:expert-review model token-hour spend for 5 scheduled agents
```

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
