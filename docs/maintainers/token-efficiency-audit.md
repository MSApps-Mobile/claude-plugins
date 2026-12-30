# Maintainer notes — token-efficiency-audit

These notes are for people who maintain the plugin. They are not part of the published package. The Claude plugin directory, for an unverified organization, accepts the manifest, license, readme, icon, and skill markdown. It refuses a file that begins with `#!`, package-manager files, and extra manifests such as `.claude-plugin/config.json`.

The audit instructions live in `plugins/token-efficiency-audit/skills/token-efficiency-audit/SKILL.md`. The expert persona lives in `plugins/token-efficiency-audit/skills/token-efficiency-expert/SKILL.md`.

## Published layout

```
plugins/token-efficiency-audit/
├── .claude-plugin/
│   ├── icon.png
│   └── plugin.json
├── LICENSE
├── README.md
└── skills/
    ├── token-efficiency-audit/
    │   ├── SKILL.md
    │   └── references/optimization-patterns.md
    └── token-efficiency-expert/
        └── SKILL.md
```

## Rules for changes

- Keep every shipped file generic. Do not add names, email addresses, local file paths, page ids, task names, run history, or a connector list copied from one person's setup. Anything a run needs (for example the Notion page to archive under) is asked at runtime, or read from config the user points at.
- Run history and notes from a specific installation do not belong in this repository. Keep them in private notes.
- Changes to this plugin go through a pull request. Do not commit or push from the skill.
- Version numbers are owned by the release workflow (see `CONTRIBUTING.md`). The directory-clean package sets `1.0.7` in `plugin.json` and in the marketplace entry so a directory submission can name that version. `scripts/check-no-manual-bump.py` allows only that `1.0.6` → `1.0.7` step, and only when a commit carries `Directory-Pin: token-efficiency-audit 1.0.7`. Merging still patch-bumps on `main` unless a maintainer holds the release.
- The marketplace entry for this plugin uses `info@msapps.mobi` as the author email. That address is a placeholder pending an owner decision. `plugin.json` has no author email, because the manifest schema does not require one.
- Before a pull request, run `claude plugin validate plugins/token-efficiency-audit` and the checks in `.github/workflows/validate-pr.yml`, including `scripts/check-directory-package.py`.
- Do not put `CLAUDE.md`, `MAINTAINERS.md`, `CONNECTORS.md`, `.claude-plugin/config.json`, scripts, or package-manager files back into this plugin folder. The directory check fails the build if they reappear.

## Where the removed files went

- `MAINTAINERS.md` — this document.
- `CONNECTORS.md` — the connector list is in the plugin `README.md`. Notion is optional and only used after the user names a parent page.
- `.claude-plugin/config.json` — SOSA level 3, impact high, the four pillar notes, and the `sosa-compliance-checker` dependency are in the plugin `README.md`. The directory rejects extra manifest keys, so they are not in `plugin.json`.

## Versions

| Version | What changed |
| --- | --- |
| 1.0.7 | Directory-clean package. Removed maintainer notes, the connector page, and `.claude-plugin/config.json` from the published folder. Skills ask before any write outside the conversation. |
| 1.0.6 | Removed the old instruction file that told an agent to run unattended, read transcripts, and push to `main` (issue #95, PR #133). |
