# Contributing to Claude Plugins Marketplace

Thank you for your interest in contributing! This project is the largest open-source plugin marketplace for Claude, and we welcome contributions from the community.

## Ways to Contribute

### Report Bugs
- Open a [bug report](https://github.com/MSApps-Mobile/claude-plugins/issues/new?template=bug_report.md) with a clear description
- Include steps to reproduce, expected behavior, and actual behavior
- Add relevant logs or screenshots if possible

### Suggest New Plugins
- Open a [plugin proposal](https://github.com/MSApps-Mobile/claude-plugins/issues/new?template=new_plugin_proposal.md)
- Describe the integration, what tools it should expose, and the use case
- Bonus: link to the service's API documentation

### Submit a New Plugin
1. Fork the repository
2. Create a feature branch: `git checkout -b plugin/your-plugin-name`
3. Build your plugin following the structure below
4. Ensure it passes SOSA™ compliance checks
5. Submit a pull request
### Improve Documentation
- Fix typos, clarify instructions, or add examples
- Documentation PRs are always welcome and reviewed quickly

## Plugin Structure

Each plugin lives in its own folder under `plugins/` and follows the layout the
existing plugins use (see any folder under [`plugins/`](plugins/) for a worked example):

```
plugins/your-plugin-name/
├── .claude-plugin/
│   └── plugin.json          # name, version, description, author
├── README.md                # what it does, setup, examples
├── CONNECTORS.md            # (if it needs connectors / MCP servers) what and why
└── skills/
    └── your-skill-name/
        ├── SKILL.md         # the skill itself
        └── references/      # (optional) supporting docs the skill loads
```

A plugin that ships an MCP server adds a `.mcp.json` at the plugin root (e.g.
[`plugins/apollo/.mcp.json`](plugins/apollo/.mcp.json)) and documents every server it starts in `CONNECTORS.md`.

### The bar for a new plugin

A new-plugin PR is ready for review when:

1. The folder follows the layout above and `plugin.json` is valid.
2. **The plugin is listed in [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json).**
   A plugin folder that is not in the manifest is not installable from the marketplace;
   CI checks the two agree (`scripts/check-marketplace-coverage.py`).
3. It passes the SOSA™ lint (`scripts/sosa-lint.sh`, run by CI on every PR).
4. Its README says what it needs (accounts, connectors, env vars) and what it will never do.

Not sure a plugin fits? Open a [plugin proposal](https://github.com/MSApps-Mobile/claude-plugins/issues/new?template=new_plugin_proposal.md) first.

## Development Guidelines

### Code Standards
- Follow the existing style of the plugin you are changing (most plugins are skills — Markdown — rather than compiled code)
- Add error handling for all API calls
- Include rate limiting where appropriate
- Never hardcode credentials — use environment variables or config files
### SOSA™ Compliance
All plugins must adhere to the SOSA™ (Supervised, Orchestrated, Secured, Accountable) framework:

- **Supervised**: Log all significant actions for auditability
- **Orchestrated**: Follow defined workflow patterns
- **Secured**: Isolate credentials, use granular permissions
- **Accountable**: Operate within clearly defined scope boundaries

### Testing
- Test your plugin with both Claude Code CLI and Cowork desktop app
- Verify all tool definitions are correct and well-documented
- Test edge cases: invalid inputs, expired tokens, rate limits

## Pull Request Process

1. Update the README if your plugin adds new functionality
2. Ensure your code follows the existing style
3. Write a clear PR description explaining what your plugin does
4. Reference any related issues
5. A maintainer will review your PR — expect feedback within a few days

## Versions are bumped by the release workflow, never by a PR

`.github/workflows/release.yml` patch-bumps the version of every plugin that
changes on a merge to main (`scripts/bump-version.sh`), in `plugin.json` and in
the matching `marketplace.json` entry, and tags the release. So:

- **Do not change `version`** in `plugins/<name>/.claude-plugin/plugin.json` or in
  `.claude-plugin/marketplace.json` in a PR. A hand bump stacks on the automatic one
  (a PR that set 1.0.4 would ship 1.0.5).
- CI enforces it: the `No manual version bump` job in `validate-pr.yml`
  (`scripts/check-no-manual-bump.py`) fails a PR whose version differs from its merge base
  with main. A brand-new plugin keeps the version it is created with, and the release
  workflow's first run on it ships one patch above that (created at 0.1.0, first release
  0.1.1, as `mac-agent-hygiene` did).
- A `marketplace.json` entry changed to equal the PR's unchanged `plugin.json` version is
  allowed: that is the `python3 scripts/marketplace-versions.py --sync-all` drift repair.

### Minor or major release

`release.yml` has no bump-type input and always patch-bumps on top of whatever
`plugin.json` holds, so a minor or major release ships one patch above the version you set
(`rtl-chat-fixer` was set to 0.2.0 by hand in 551f622 and released as 0.2.1 in cb178d4). The
exact, auditable procedure:

1. In the PR run `scripts/bump-version.sh <plugin> minor` (or `major`), which sets
   `plugin.json` and the `marketplace.json` entry together.
2. Put a trailer line in one of the PR's commit messages: `Release-Bump: <plugin> <new version>`
   (for example `Release-Bump: alpha 1.1.0`).
3. CI accepts the change only when the trailer names that plugin and exactly that version
   and the change is a minor or major step; a patch bump, a downgrade or a mismatched
   trailer still fails. `scripts/check-no-manual-bump.test.py` pins each case.
4. On merge the release workflow patch-bumps, so the plugin ships as x.(y+1).1 (or
   (x+1).0.1).

### Directory package pin

`token-efficiency-audit` `1.0.6` → `1.0.7` is the one patch a PR may set. The
Claude directory submission names that version, so the manifest has to carry it
before merge. CI accepts it only when a commit message contains
`Directory-Pin: token-efficiency-audit 1.0.7`. Any other patch still fails.
Merging still patch-bumps, so hold the release if `1.0.7` must be the tag.

Reverting a release or any other version change still goes through a maintainer.

## Good First Issues

Look for issues tagged [`good first issue`](https://github.com/MSApps-Mobile/claude-plugins/labels/good%20first%20issue) — these are great starting points for new contributors.

## Code of Conduct

This project follows the [Contributor Covenant](CODE_OF_CONDUCT.md). By taking part you agree to uphold it; report unacceptable behavior to michal@msapps.mobi.

## Questions?

Open an issue or reach out — we're happy to help you get started.