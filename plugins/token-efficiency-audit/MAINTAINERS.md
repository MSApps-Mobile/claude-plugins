# Maintainer notes — token-efficiency-audit

This file is for people who maintain the plugin. It is not loaded as project context by Claude Code. The audit instructions live in `skills/token-efficiency-audit/SKILL.md`, and the expert persona in `skills/token-efficiency-expert/SKILL.md`.

## Layout

```
token-efficiency-audit/
├── .claude-plugin/        plugin manifest and SOSA config
├── CONNECTORS.md          connectors the plugin can use
├── MAINTAINERS.md         this file
├── README.md
└── skills/
    ├── token-efficiency-audit/    the audit skill (Plan → Act → Verify)
    │   └── references/optimization-patterns.md
    └── token-efficiency-expert/   Dr. Noa Reshef, the token-economics expert persona
```

## Rules for changes

- Keep every shipped file generic. Do not add names, email addresses, local file paths, page ids, task names, run history or connector lists from any one person's setup. Anything a run needs from the user (for example the Notion page to archive reports under) is asked at runtime or comes from user config.
- Run history and self-learning notes from a specific installation do not belong in this repository. Keep them in your own private notes or workspace.
- Changes to this plugin go through a pull request.
- Do not edit `version` by hand. The release workflow bumps it on merge.
- Before a pull request, run `claude plugin validate plugins/token-efficiency-audit` and the checks in `.github/workflows/validate-pr.yml`.
