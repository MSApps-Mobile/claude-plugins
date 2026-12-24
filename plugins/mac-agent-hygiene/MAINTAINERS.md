# mac-agent-hygiene — notes for agents working on this plugin

## Architecture

- `scripts/hygiene.sh` is the only place that decides what is removable. `check_item <category> <path>`
  is called by `plan` (labels candidates) and again by `apply` (re-validates every path in the plan
  file before removing). Do not add a second code path that deletes.
- `server/index.js` frames stdio JSON-RPC for MCP with no dependencies. It keeps plans in memory for
  30 minutes keyed by a hash of the remove-set; `hygiene_apply` requires a live `plan_id` and
  `confirm: true`, writes the remove-set to a 0600 temp file and calls `hygiene.sh apply`.
- `scripts/install-launchd.sh` copies `hygiene.sh` to `~/.local/share/mac-agent-hygiene/` (stable path;
  the plugin cache path moves on every update), renders `launchagent.plist.template` by bash
  substitution (no sed — `&`/`#` in `$HOME` are safe), then `bootout` + `bootstrap` (retried) and
  verifies the loaded job path. It adopts (unloads) the hand-rolled predecessor `com.opsagents.dev-cache-cleanup` if present.

## Invariants (do not relax)

- Browser profiles: cache-subfolder allowlist only; profile with `SingletonLock` or open files skipped.
- Worktrees: linked (`[ -f .git ]` AND git-dir ≠ common-dir), in scope (direct child matching
  `HYG_WT_GLOB`, or ≤ `HYG_WT_DEPTH` deep under a `HYG_WT_NESTED` dir), untouched > age, nobody's cwd,
  not locked, clean (or dirty ONLY with the fixed agent-scaffold shapes in `wt_scaffold_path`, whose
  `docs/qa/<id>` must be an id the worktree declares, archived and verified before removal and restored
  if the remove fails; card d9GJrXfc), and pushed / merged-PR head / merged PR on the same branch whose commits cover every local-only
  commit subject. `gh` failure ⇒ keep. Never `--force`. macOS `/bin/bash` is 3.2: no `declare -A`;
  per-repo gh results are cache files in `$TMPD`.
- Live phase folders (card wURBXBTk, the legs of skills-and-plugins `scripts/phase-worktree-cleanup.mjs`,
  card 9X0oxnMt): after a category says removable, `check_item` runs `live_phase_keep` on every path under
  `HYG_WT_ROOT`. KEEP on an `.in-use-by-*` marker (candidate or any ancestor below the top-level scan dir),
  a `launch.log` newer than `HYG_LIVE_TTL_MIN` (180), or a process cwd at/under an ancestor. lsof missing
  or failing with no output ⇒ `cwd-unmeasured` ⇒ KEEP (fail closed). `HYG_LSOF` defaults to
  `/usr/sbin/lsof`, else `/usr/bin/lsof` (absolute paths only, never PATH). `apply` re-reads cwds. Keep these legs in step
  with that script; never add an `--ended`-style bypass here (the LaunchAgent never owns a phase).
- DerivedData skipped while Xcode builds. Never sudo. Paths outside `$HOME` refused at apply.
- System binaries by absolute path; explicit PATH in the plist; `mktemp` with a `${TMPDIR:-/tmp}` template.
- Paths compared as fixed strings (never a grep pattern); `.`/`..` components refused at the apply gate; every
  category checks `dirname`/`basename`, not a glob across `/`. Environment > config file > defaults.
- Config values are literal data (0.1.12): roots and cache entries are validated by `root_ok` (absolute, below
  `$HOME`, never `$HOME`/`/`/an ancestor as written or resolved, no glob characters); a bad value exits 2 before
  any listing. Lists are one entry per line (`read_list`), never word-split or globbed. Every candidate passes
  `path_safe` (no symlink component below `$HOME`, resolves to `$RHOME/<same relative path>`) in `check_item`
  and again in `remove_item` right before the delete, and only `$RESOLVED` is passed to `rm`.

## Testing

```bash
bash -n scripts/*.sh && node --check server/index.js
bash tests/hygiene-worktrees.test.sh        # fixture git repos + stubbed gh; runs on Linux too
bash tests/hygiene-wt-scan-roots.test.sh    # default scope incl. ~/code/_worktrees, keep rules, status count
bash tests/hygiene-wt-scaffold.test.sh      # agent-scaffold-only dirt: archived, then removed; real dirt kept
bash tests/hygiene-live-phase.test.sh       # live phase folders keep their worktrees; stubbed lsof
bash tests/hygiene-keeps-logins.test.sh     # macOS only
bash tests/hygiene-path-hardening.test.sh   # roots/lists as literal data, symlinked components; macOS + Linux
bash scripts/hygiene.sh status
bash scripts/hygiene.sh plan | awk -F'\t' '{print $1, $2, $4}' | sort | uniq -c
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' | node server/index.js
```

## Known issues

- The SingletonLock check is existence-only; a stale lock from a crashed browser makes that profile
  skip forever (safe, silent). Classifying stale locks is a possible follow-up — never by deleting the lock.
- Merged-PR detection is GitHub-only (`gh`). Other forges fall back to pushed-only.
