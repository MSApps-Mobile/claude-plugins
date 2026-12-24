# Safety model — the measurements behind each rule

Every rule in `scripts/hygiene.sh` exists because of something measured on a real agent Mac. This
file keeps the reasons next to the rules so nobody loosens one without knowing what it cost.

## Browser profiles are logins, not caches

`~/.cache/playwright-*` directories are persistent Chromium profiles used by agents to drive
authenticated sites. On the reference machine, 48 of them held 7.2 GB — 3.6 GB of that was
Chromium's own regenerable caches, the rest was session state. Deleting a profile logs the agent out
of that site, and re-login is a human action (passkeys, 2FA, bot checks). So:

- Only the fixed allowlist of cache subfolders is ever removed. `Cookies`, `Local Storage`,
  `IndexedDB`, `Login Data`, `Local State`, `Preferences`, `Session Storage` and `Network` are never
  listed as candidates, in plan or in apply.
- A profile whose `SingletonLock` symlink exists, or that has files open (`lsof +D`), is skipped as a
  whole. The lock test is existence-only on purpose: a stale lock from a crashed browser makes the
  routine skip that profile forever — a silent no-op, not data loss. Never delete the lock to "fix"
  it; clearing a lock a live sibling holds kills that session's in-flight work.

These rules are enforced by `tests/hygiene-keeps-logins.test.sh` (macOS only; fixture HOME, touches nothing
real): known-positive caches are planned, known-negative login paths are never listed and `apply` refuses a
hand-written plan naming them, and a `SingletonLock` profile is kept whole. Run it before loosening any rule above.

## Worktrees may be the only copy of something

Agents create linked worktrees (`git worktree add`) per task. On the reference machine 774 of them
held most of the 233 GB under `~/code` (up to 1 GB each); 500 had not been touched in a week. But a dirty worktree or one with unpushed commits
can be the only copy of real work, and no board signal says which. Removal therefore requires ALL of:

1. untouched for `HYG_WT_AGE_DAYS` — no regular file inside (outside `.git`) newer than the age, not
   just the directory mtime (editing a nested file would otherwise leave the top-level mtime old);
2. no process has its cwd inside (`lsof -d cwd`) — a live session may be parked there;
3. `.git` is a FILE (a linked worktree) and `git rev-parse --git-dir` differs from `--git-common-dir`
   (a submodule also has a `.git` file). A `.git` directory means a full clone, which is left alone —
   the enumerator prunes it and never lists it. The common idiom `[ -d .git ]` is false for a worktree
   and is exactly the wrong test here;
4. `git status --porcelain` is empty — no modified, staged or untracked files;
5. HEAD is contained in a remote-tracking ref (`git branch -r --contains HEAD`), OR equals the head
   SHA of a merged pull request (`gh pr list --state merged --json headRefName,headRefOid`). The
   second branch exists because squash merges land content without making the branch commit an
   ancestor of `main`. OR the branch has a merged PR (same `headRefName`) and EVERY commit reachable
   from HEAD but from no remote ref (`git log HEAD --not --remotes`) has a subject equal to one of the
   PR's commit headlines (`gh pr view --json commits`), or starting with one that gh truncated with
   "…" (prefix ≥ 20 chars). Pipeline sessions rebase or force-push after the worktree's last commit,
   so the exact-SHA test alone kept 65 merged branches (21.9 GB) on the reference machine. One
   unmatched subject (work that landed under another title, or never landed) ⇒ KEPT. If `gh` is
   missing or fails, the merged-PR file is empty and the worktree is KEPT.

Scope: a direct child of `HYG_WT_ROOT` matching `HYG_WT_GLOB`, or a worktree at most `HYG_WT_DEPTH`
levels deep under a top-level dir named in `HYG_WT_NESTED` (default `wt` and `_worktrees`, one per line: phase sessions create
`wt/{sup,ref,pipe}-*/...`, 163 GB in 842 dirs the direct-child scan never saw; other agents create
`_worktrees/<card>/`, 21 GB in 62 worktrees, card uO9PFYg8). A person's own
`~/code/project/feature` worktree is out of scope. `tests/hygiene-worktrees.test.sh` covers these rules
with fixture repos and a stubbed `gh`.

Removal uses `git worktree remove <path>` without `--force` (git refuses a dirty tree on its own as a
second line of defence) followed by `git worktree prune` in the main repository.

The first real run on the reference machine removed 420 worktrees / 133 GB and kept 80 — every kept
one was dirty, unpushed, in use, or a full clone.

## Paths are compared as strings, never as patterns

A worktree named `wt-[x` once slipped past a cwd check that used the path as a `grep` pattern (the `[`
made the expression invalid, grep exited 2, and the gate was silently skipped). The cwd set is now
read once per run and compared with `=` / a quoted `case` prefix. The apply gate also refuses any
path with a `.` or `..` component before any category check runs, and each category checks
`dirname`/`basename` equality rather than a glob that `*` could stretch across `/`.

## Config values are literal data, and a path is removed only where it really lives (0.1.12)

A root or cache value decides what `rm -rf` may reach, so it is checked before anything is listed:

- `HYG_DERIVED_DATA`, `HYG_PLUGIN_CACHE`, `HYG_WT_ROOT`, every `HYG_MODEL_CACHES` entry and the directory part
  of `HYG_PW_GLOB` must be absolute, one line, free of `*` `?` `[` and of `.`/`..` components. After repeated
  and trailing slashes are squeezed, a value that is `$HOME`, `/` or an ancestor of `$HOME`, as written or as
  resolved on disk (`cd -P`), or that is not written strictly below `$HOME`, stops the run with exit 2.
  Nothing is planned or removed on a bad config. A root below `$HOME` that resolves elsewhere through a
  symlink is accepted, but every candidate under it is refused by the per-candidate check below.
- Lists are one entry per line and are never word-split or globbed: a space is part of the path. A legacy
  one-line, space-separated value is read as one path (it matches nothing) and a warning names it.
- `HYG_PW_GLOB` is a literal directory plus one name pattern (`*` and `?` only); `find -type d -name` matches it,
  so a symlinked profile is never listed.
- Every candidate, in plan and again in apply right before the delete, must be canonical text strictly below
  `$HOME`, have no symlink in any component below `$HOME` (`symlink-in-path`), and resolve to exactly the
  physical home plus the same relative path. Only that resolved path is passed to `rm -rf --`. A path that is
  missing, non-canonical (`//`, a trailing `/`) or resolves elsewhere is refused.

`tests/hygiene-path-hardening.test.sh` covers each rule, with known-positive controls, under `/bin/bash` 3.2 with
BSD tools on macOS and bash 5 with GNU tools on Linux.

## launchd does not give you a PATH

A script that works in Terminal fails under launchd because launchd's job PATH lacks Homebrew and
may lack `/usr/sbin`. Measured failures: bare `ioreg`, `lsof`, `gh` "command not found" only when
scheduled. Hence the plist carries an explicit `PATH` and the scripts call `/usr/sbin/lsof`,
`/usr/bin/find`, `/bin/launchctl` and friends by absolute path, and the installer detects the
Homebrew bin that holds `gh` at install time and bakes it into the rendered plist. The plist points at
a stable copy of the script under `~/.local/share/mac-agent-hygiene/`, never into the plugin cache,
whose path carries a version hash and moves on every plugin update.

Reinstall means `launchctl bootout` + `launchctl bootstrap`. `launchctl kickstart` alone runs the
OLD job definition. The installer verifies the loaded job's path equals the plist it just wrote.

## `mktemp` on macOS ignores an overridden `TMPDIR` unless you give it a template

A bare `mktemp` lands in the system temp dir even when `TMPDIR` is set; only
`mktemp "${TMPDIR:-/tmp}/name.XXXXXX"` honours the override. The scripts use the template form and
`trap` the cleanup, so a test harness can redirect temp files and prove nothing leaks.

## Xcode DerivedData during a build

DerivedData is pure build output and safe to delete — except while a build is writing to it, which
produces confusing compiler errors. The routine checks `pgrep -x xcodebuild|Xcode|XCBBuildService`
and skips the whole category while any is running. iOS Simulator images and `iOS DeviceSupport` are
NOT touched: simulators hold app data and DeviceSupport belongs to the currently paired phone.

## Why plan → confirm → apply, and why the same function decides twice

A dry run that uses one code path and an apply that uses another is how "safe" cleanups delete the
wrong thing. Here `check_item category path` is the only judge; `plan` calls it to label candidates,
`apply` calls it again on every path in the plan file before `rm`/`worktree remove`. Anything that
changed in between — a worktree that got a new commit, a profile that opened — is reported as
`refused` with the reason. Plans expire after 30 minutes so a stale plan cannot be replayed.

## Session transcripts

`~/.claude/projects` grows with every session (13.5 GB on the reference machine). Claude Code prunes
it itself using `cleanupPeriodDays` in `~/.claude/settings.json`. The routine only reports the
setting; editing a user's settings file from a cleanup script is out of scope.
