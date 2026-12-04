# mac-agent-hygiene

**Keeps a Mac that runs Claude Code agents from filling its disk.** A daily LaunchAgent plus an MCP
server that clear regenerable caches and reap stale git worktrees — after a dry run, with per-item
reasons, and only for things that are already somewhere else.

Home page: https://claudeservices.ai/plugins#mac-agent-hygiene

## What It Does

On one 926 GB Mac running Claude Code agents, free space had fallen to 16 GB. Downloads, Documents
and Desktop together held 2 GB. The space was in:

| Where | Size | What it was |
|---|---|---|
| `~/code/*wt-*` | most of the 233 GB under `~/code` | 774 linked git worktrees (up to 1 GB each) agents created per task and never removed |
| `~/.claude/plugins/cache/temp_git_*` | 34 GB | 937 leftover clones from plugin installs |
| `~/.cache/playwright-*` | 7 GB | agent browser profiles — half of it Chromium's regenerable caches |
| `~/Library/Developer/Xcode/DerivedData` | 6 GB | build output |
| `~/.claude/projects` | 13 GB | session transcripts (Claude Code prunes these itself) |

This plugin turns the fix into a routine any Mac can install:

- **`hygiene_status`** — read-only snapshot.
- **`hygiene_plan`** — dry run: every candidate with `remove` / `keep`, size and reason.
- **`hygiene_apply`** — removes only the planned items, re-checking each one at apply time; needs the
  `plan_id` and `confirm: true`.
- **`hygiene_schedule`** — install / inspect / remove the daily LaunchAgent (`com.msapps.mac-agent-hygiene`,
  04:30 by default).

A worktree is removed only when it is untouched for 7 days, clean, nobody's current directory, and
its HEAD is pushed (or is the head of a merged pull request, or every local-only commit of a rebased
branch appears in that branch's merged pull request). Browser profiles are logins: only their
cache subfolders go; cookies and local storage stay. DerivedData is skipped while Xcode builds.
Nothing is removed under a running agent phase folder: a folder above the worktree with an
`.in-use-by-*` marker, a `launch.log` written in the last 3 hours (`HYG_LIVE_TTL_MIN`), or a process
sitting in it keeps every worktree below it. If `lsof` cannot list process folders, nothing under
`~/code` is removed that run. Every removal and every refusal is logged with its reason and path. The
full reasoning is in `skills/mac-agent-hygiene/references/safety-model.md`.

First real run on the reference machine: 420 worktrees removed (133 GB), 80 kept because they were
dirty, unpushed or in use; disk went from 16 GB free to 219 GB free.

## Prerequisites

- macOS (Apple Silicon or Intel), Node.js 18+ (for the MCP server; the scripts themselves are bash).
- Optional: GitHub CLI `gh`, authenticated — enables the merged-PR check for squash-merged worktrees.
  Without it the routine keeps any worktree whose HEAD is not on a remote ref.
- No `sudo`. Nothing is installed outside `~/Library/LaunchAgents`, `~/Library/Logs` and
  `~/.local/share/mac-agent-hygiene` (a stable copy of `hygiene.sh` the LaunchAgent runs, so a plugin
  update never leaves the scheduled job pointing at a moved file — re-run install after updating).

## Setup

### 1. Install the plugin

Claude Code:

```
/plugin marketplace add MSApps-Mobile/claude-plugins
/plugin install mac-agent-hygiene@msapps-plugins
```

Cowork: **Settings → Plugins → Marketplaces → Add → `MSApps-Mobile/claude-plugins`** → search
*mac-agent-hygiene* → Install.

### 2. Look before you clean

Ask Claude: *"hygiene status"* — then *"plan a cleanup"*. Read the `keep` reasons; they are the
routine protecting work in progress.

### 3. Apply, then schedule

*"apply the plan"* removes the planned items. *"install the hygiene agent"* schedules the daily run.
The log is `~/Library/Logs/mac-agent-hygiene.log`.

### Optional configuration

`~/.config/mac-agent-hygiene/config.env`:

```bash
HYG_WT_ROOT="$HOME/code"      # where agent worktrees live
HYG_WT_GLOB="*wt-*"           # how they are named
HYG_WT_NESTED="wt
_worktrees"                    # also ~/code/wt/*/... and ~/code/_worktrees/*/... (one name per line); "" = off
HYG_WT_DEPTH=3
HYG_WT_AGE_DAYS=7
HYG_MODEL_CACHES="$HOME/.cache/whisper
$HOME/.cache/codex-runtimes"    # one path per line
HYG_MODEL_CACHE_AGE_DAYS=7     # model caches go only when idle this long
HYG_SCAFFOLD_ARCHIVE="$HOME/.local/state/mac-agent-hygiene/scaffold-archive"  # where agent scaffolding is tarred before its worktree goes
```

Environment variables win over the config file, so one MCP call can override one value for one run.

Root and cache values are literal data (0.1.12). `HYG_DERIVED_DATA`, `HYG_PLUGIN_CACHE`, `HYG_WT_ROOT`,
each `HYG_MODEL_CACHES` entry and the directory part of `HYG_PW_GLOB` must be an absolute path below `$HOME`:
`$HOME` itself, `/`, an ancestor of `$HOME`, anything that resolves to one of those, a path outside `$HOME`, a relative path, a
`.`/`..` component or a `*` `?` `[` stops the run with exit 2 before anything is listed. Lists
(`HYG_MODEL_CACHES`, `HYG_WT_NESTED`) hold one entry per line; a space is part of the path. A one-line,
space-separated value from an older config is read as ONE path (it then matches nothing) and a warning names
it. `HYG_PW_GLOB` is a directory plus one name pattern using only `*` and `?`. Every candidate is refused
(`symlink-in-path`) if any path component below `$HOME` is a symlink, and only its resolved physical path is
passed to `rm`.
"Clean" means `git status --porcelain` is empty — gitignored files (a local `.env`, `node_modules`)
are removed together with a clean worktree.
Agent scaffolding (card d9GJrXfc): a worktree whose ONLY dirt is untracked `PROMPT.md` (top level) or files under `docs/qa/<card id>/` is not "uncommitted work", where `<card id>` must be the Trello shortLink the worktree itself declares (its branch `card/<id>-…` or an `<id>` token of its folder name, e.g. `qa-GTFuHzt9`); any other folder, such as `docs/qa/database/`, is real work and keeps the tree. It is removable (reason `<pushed|merged-pr-head|merged-pr-commits>-scaffold-only`) once apply has tarred those files to `HYG_SCAFFOLD_ARCHIVE/<date>/` and verified the archive; then the plain `git worktree remove` (never `--force`) runs. If that remove fails, the files are put back from the tarball. A locked worktree (`git worktree lock`) is always kept (reason `locked`). Any tracked or staged change, or any other untracked file, keeps `dirty-uncommitted-work` as before.

### Without the MCP server

```bash
bash scripts/hygiene.sh status
bash scripts/hygiene.sh plan            # dry run, TSV: category action kb reason path
bash scripts/hygiene.sh run             # plan + apply (what the LaunchAgent runs)
bash scripts/install-launchd.sh install # or: status | uninstall
```

## Skills

| Skill | Purpose |
|---|---|
| `mac-agent-hygiene` | The plan → confirm → apply routine, what is and is not removed, configuration, how to read a result |

## Architecture

```
mac-agent-hygiene/
├── .claude-plugin/plugin.json
├── .mcp.json                      # node ${CLAUDE_PLUGIN_ROOT}/server/index.js (stdio)
├── server/index.js                # zero-dependency MCP server: 4 tools, plan→confirm gate
├── scripts/
│   ├── hygiene.sh                 # status | plan | apply <planfile> | run — ONE eligibility function
│   ├── install-launchd.sh         # install | status | uninstall the daily agent
│   └── launchagent.plist.template # rendered (bash substitution) from $HOME + detected Homebrew path
├── skills/mac-agent-hygiene/
│   ├── SKILL.md
│   └── references/safety-model.md
├── commands/hygiene-status.md     # /hygiene-status
├── CLAUDE.md · CONNECTORS.md · README.md
```

## Execution Model

**Impact Level:** Medium (deletes regenerable caches and clean, pushed worktrees under `$HOME`)
**Plan:** `hygiene_plan` lists every candidate with remove/keep, size and reason — a dry run, nothing deleted.
**Act:** `hygiene_apply` (plan_id + confirm) re-checks each item and removes only those that still qualify.
**Verify:** per-item outcome (removed / refused + reason), MB freed and `df` after; every run appends to `~/Library/Logs/mac-agent-hygiene.log`.

## SOSA

- **Supervised** — every removal is planned first with a reason; apply needs the plan id and an
  explicit confirm; the scheduled run only touches regenerable caches and clean, pushed, week-old
  worktrees.
- **Orchestrated** — status → plan → re-check → apply → log, in that order, always.
- **Secured** — local filesystem only; the one network call is an optional read-only `gh` query;
  never sudo, never login state, never dirty or unpushed work, paths outside `$HOME` refused.
- **Agents** — R=mac-hygiene · T=bash, launchd, git, gh(read) · M=30-minute plan cache + append-only
  log · P=status-plan-confirm-apply.

## Author

MSApps — https://claudeservices.ai · led by a Claude Certified Architect.
MSApps is Certified in the [Claude Partner Network](https://claude.com/partners).

Related: [`mac-disk-cleaner`](../mac-disk-cleaner) for interactive, one-off disk exploration on any Mac.
Preparing for a Claude certification? The Cert Trainer by OpsAgents AI — an independent study tool, not affiliated with Anthropic: https://architect.opsagents.agency

## License

MIT
