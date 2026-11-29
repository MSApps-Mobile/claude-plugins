# Notion Memory — Claude Plugin by MSApps

Give Claude long-term memory across sessions, kept in your own Notion workspace.

## What it does

- **Remembers** preferences, tools and communication style when you ask it to
- **Tracks** decisions with reasoning and dates
- **Archives** session summaries for seamless handoffs
- **Stores** quick facts and project context
- **Forgets** on command: it deletes only the entry you name, after confirming it with you

Memory lives in a "Claude Memory" page in your Notion workspace, organized into Profile, Projects, Decisions Log, Session Archive and Quick Facts.

## Installation

**Claude Code (CLI):**
```bash
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install notion-memory@msapps-plugins
```

**Cowork:** Settings → Plugins → Marketplaces → Add `MSApps-Mobile/claude-plugins` → Install.

## Requirements

- Notion connector (Claude Code MCP or Cowork Settings)

## Example requests

"Remember I prefer dark mode", "What do you know about project X?", "Save what we did today", "Forget my old address".

## Structure

```
plugins/notion-memory/
├── .claude-plugin/plugin.json
├── README.md
├── MAINTAINERS.md
└── skills/notion-memory/SKILL.md
```

## License

MIT.
