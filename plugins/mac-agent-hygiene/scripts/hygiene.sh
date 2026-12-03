#!/bin/bash
# mac-agent-hygiene — keeps a Mac that runs Claude Code agents from filling its disk.
#
#   hygiene.sh status            key<TAB>value lines (read-only)
#   hygiene.sh plan              category<TAB>action<TAB>kb<TAB>reason<TAB>path  (read-only dry run)
#   hygiene.sh apply <planfile>  re-checks every "category<TAB>path" line in <planfile> and removes
#                                only the ones that STILL qualify; prints result lines
#   hygiene.sh run               plan + apply everything eligible (what the LaunchAgent calls)
#
# It only ever removes things that regenerate themselves or that already live somewhere else:
#   derived-data     ~/Library/Developer/Xcode/DerivedData/*       skipped while Xcode builds
#   plugin-clones    ~/.claude/plugins/cache/temp_git_*            leftover plugin-install clones >24h
#   browser-caches   cache subfolders INSIDE ~/.cache/playwright-* persistent profiles — the
#                    profiles are logins; Cookies / Local Storage / IndexedDB / Login Data stay
#   model-caches     whole directories listed in HYG_MODEL_CACHES, not MODIFIED for HYG_MODEL_CACHE_AGE_DAYS
#                    (directory mtime — a model that is only read is still removed after the window and
#                    re-downloaded on next use; raise the window for models that must stay warm)
#   worktrees        linked git worktrees (.git is a FILE) up to HYG_WT_DEPTH levels under HYG_WT_ROOT:
#                    a direct child matching HYG_WT_GLOB, or anything below a top-level dir named in
#                    HYG_WT_NESTED (default "wt _worktrees": ~/code/wt/{sup,ref,pipe}-*/..., ~/code/_worktrees/...).
#                    No file newer than
#                    HYG_WT_AGE_DAYS, clean, nobody's cwd, and HEAD on a remote ref, or a merged PR for
#                    the branch: exact head SHA, or (rebased / force-pushed heads) every local-only
#                    commit subject matches one of the PR's commits. Dirty / unpushed / in-use: KEPT.
#                    Exception (card d9GJrXfc): dirt that is ONLY untracked agent scaffolding (PROMPT.md,
#                    docs/qa/<card>/... for the card id the worktree's branch or folder declares) is tarred
#                    to HYG_SCAFFOLD_ARCHIVE/<date>/ first, then the tree goes; a failed remove restores it.
#                    A locked worktree (`git worktree lock`) is always kept.
#                    While the disk is LOW (free < HYG_LOW_GB, default 30) the idle window shrinks to
#                    HYG_WT_AGE_LOW_DAYS (default 2) when that is smaller than HYG_WT_AGE_DAYS: a pushed or
#                    merged worktree that is merely a few days old is then removable. Dirty / unpushed /
#                    in-use / locked trees are kept exactly as before. Every kept tree carries its reason
#                    in the plan row, and `plan` logs a per-category count of keep reasons.
#   tool-caches      package-manager download caches that the tool rebuilds itself (card FizQP9rq):
#                    ~/.cache/uv (HYG_UV_CACHE) and ~/.npm (HYG_NPM_CACHE). Never rm -rf: the tool's own
#                    command runs. Normal disk: `uv cache prune` / `npm cache verify` (drop only unused
#                    entries). Disk LOW and nothing holds the directory open: `uv cache clean` /
#                    `npm cache clean --force` (everything re-downloads on next use). A running uv / npm
#                    process, or a long-lived `uvx` tool with files open under the cache, keeps it from
#                    the full clean. The size in the plan row is an upper bound; apply reports what was
#                    actually freed.
#                    Note: "clean" is `git status --porcelain`, so gitignored files (a local .env,
#                    node_modules) go with the worktree. The branch ref stays — nothing is unrecoverable.
#
# Config: ~/.config/mac-agent-hygiene/config.env (optional). Environment variables win over the
# config file, so an MCP call can override one value for one run.
# Never sudo. Never /System, /Library, ~/Library/Application Support, keychains, mail, ~/.ssh.
set -u
umask 077

# ---------- configuration: defaults < config file < environment ----------
VARS="HYG_LOG HYG_DERIVED_DATA HYG_PLUGIN_CACHE HYG_PLUGIN_CLONE_MIN_AGE_MIN HYG_PW_GLOB HYG_MODEL_CACHES HYG_MODEL_CACHE_AGE_DAYS HYG_WT_ROOT HYG_WT_GLOB HYG_WT_NESTED HYG_WT_DEPTH HYG_WT_AGE_DAYS HYG_WT_MERGED_PR_CHECK HYG_SCAFFOLD_ARCHIVE HYG_GIT HYG_GH HYG_LOW_GB HYG_WT_AGE_LOW_DAYS HYG_UV_CACHE HYG_NPM_CACHE HYG_UV HYG_NPM"
for v in $VARS; do eval "ENV_$v=\"\${$v-}\""; done
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/mac-agent-hygiene/config.env"
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
for v in $VARS; do eval "e=\"\${ENV_$v}\""; [ -n "$e" ] && eval "$v=\"\$e\""; done

HYG_LOG="${HYG_LOG:-$HOME/Library/Logs/mac-agent-hygiene.log}"
HYG_DERIVED_DATA="${HYG_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData}"
HYG_PLUGIN_CACHE="${HYG_PLUGIN_CACHE:-$HOME/.claude/plugins/cache}"
HYG_PLUGIN_CLONE_MIN_AGE_MIN="${HYG_PLUGIN_CLONE_MIN_AGE_MIN:-1440}"
HYG_PW_GLOB="${HYG_PW_GLOB:-$HOME/.cache/playwright-*}"
HYG_MODEL_CACHES="${HYG_MODEL_CACHES:-$HOME/.cache/whisper $HOME/.cache/codex-runtimes}"
HYG_MODEL_CACHE_AGE_DAYS="${HYG_MODEL_CACHE_AGE_DAYS:-7}"
HYG_WT_ROOT="${HYG_WT_ROOT:-$HOME/code}"; HYG_WT_ROOT="${HYG_WT_ROOT%/}"
HYG_WT_GLOB="${HYG_WT_GLOB:-*wt-*}"
HYG_WT_NESTED="${HYG_WT_NESTED-wt _worktrees}"   # set to "" to scan direct children only
HYG_WT_DEPTH="${HYG_WT_DEPTH:-3}"
HYG_WT_AGE_DAYS="${HYG_WT_AGE_DAYS:-7}"
HYG_WT_MERGED_PR_CHECK="${HYG_WT_MERGED_PR_CHECK:-1}"
HYG_SCAFFOLD_ARCHIVE="${HYG_SCAFFOLD_ARCHIVE:-${XDG_STATE_HOME:-$HOME/.local/state}/mac-agent-hygiene/scaffold-archive}"; HYG_SCAFFOLD_ARCHIVE="${HYG_SCAFFOLD_ARCHIVE%/}"
HYG_LOW_GB="${HYG_LOW_GB:-30}"
HYG_WT_AGE_LOW_DAYS="${HYG_WT_AGE_LOW_DAYS:-2}"
HYG_UV_CACHE="${HYG_UV_CACHE:-$HOME/.cache/uv}"; HYG_UV_CACHE="${HYG_UV_CACHE%/}"
HYG_NPM_CACHE="${HYG_NPM_CACHE:-$HOME/.npm}"; HYG_NPM_CACHE="${HYG_NPM_CACHE%/}"
HYG_DERIVED_DATA="${HYG_DERIVED_DATA%/}"; HYG_PLUGIN_CACHE="${HYG_PLUGIN_CACHE%/}"
case "$HYG_WT_AGE_DAYS$HYG_MODEL_CACHE_AGE_DAYS$HYG_PLUGIN_CLONE_MIN_AGE_MIN$HYG_WT_DEPTH$HYG_LOW_GB$HYG_WT_AGE_LOW_DAYS" in *[!0-9]*) echo "age settings must be integers" >&2; exit 2;; esac

GIT="${HYG_GIT:-}"
if [ -z "$GIT" ]; then GIT=/usr/bin/git; [ -x "$HOME/.local/bin/git" ] && GIT="$HOME/.local/bin/git"; fi   # honour a user's git shim unless HYG_GIT is explicit
GH="${HYG_GH:-}"
if [ -z "$GH" ]; then
  for c in "$(command -v gh 2>/dev/null)" /opt/homebrew/bin/gh /usr/local/bin/gh; do
    [ -n "$c" ] && [ -x "$c" ] && { GH="$c"; break; }
  done
fi

# Cache subfolders that Chromium regenerates. Fixed in code on purpose — not user-editable.
PW_CACHE_ALLOWLIST=(
  "Default/Cache" "Default/Code Cache" "Default/GPUCache"
  "Default/Service Worker/CacheStorage" "Default/Service Worker/ScriptCache"
  "Default/DawnGraphiteCache" "Default/DawnWebGPUCache"
  "GrShaderCache" "GraphiteDawnCache" "ShaderCache" "GPUPersistentCache"
)

mkdir -p "$(dirname "$HYG_LOG")" 2>/dev/null
DATA_VOL=/; [ -d /System/Volumes/Data ] && DATA_VOL=/System/Volumes/Data   # `/` is the sealed system volume on modern macOS
dfree(){ /bin/df -h "$DATA_VOL" | /usr/bin/tail -1 | /usr/bin/awk '{print $4}'; }
dfree_gib(){ /bin/df -k "$DATA_VOL" | /usr/bin/tail -1 | /usr/bin/awk '{print int($4/1048576)}'; }
# LOW = free space under HYG_LOW_GB (the same 30 GiB the mac_disk_guard uses). Read once per run; plan and
# apply are separate runs, so each decides for itself. LOW shortens the worktree idle window (never below
# what the user configured) and lets tool-caches do a full clean instead of a prune.
DISK_LOW=0; _g=$(dfree_gib); case "$_g" in ''|*[!0-9]*) ;; *) [ "$_g" -lt "$HYG_LOW_GB" ] && DISK_LOW=1;; esac
[ "$DISK_LOW" = 1 ] && [ "$HYG_WT_AGE_LOW_DAYS" -lt "$HYG_WT_AGE_DAYS" ] && HYG_WT_AGE_DAYS="$HYG_WT_AGE_LOW_DAYS"
dpct(){ /bin/df -h "$DATA_VOL" | /usr/bin/tail -1 | /usr/bin/awk '{print $5}'; }
log(){ echo "$(/bin/date '+%F %T') $*" >> "$HYG_LOG"; }
kb(){ /usr/bin/du -sk "$1" 2>/dev/null | /usr/bin/cut -f1; }
emit(){ printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5"; }   # category action kb reason path
inuse(){ /usr/sbin/lsof +D "$1" >/dev/null 2>&1; }
xcode_building(){ /usr/bin/pgrep -qx xcodebuild || /usr/bin/pgrep -qx Xcode || /usr/bin/pgrep -qx XCBBuildService; }
has_dot_component(){ case "/$1/" in */./*|*/../*) return 0;; esac; return 1; }
# Every process's cwd, read ONCE per run; compared as fixed strings (never as a pattern).
CWDS=""; load_cwds(){ [ -n "$CWDS" ] || CWDS=$(/usr/sbin/lsof -d cwd -Fn 2>/dev/null | /usr/bin/sed -n 's/^n//p'); }
cwd_inside(){ local c; load_cwds
  while IFS= read -r c; do [ -n "$c" ] || continue; [ "$c" = "$1" ] && return 0; case "$c" in "$1"/*) return 0;; esac; done <<< "$CWDS"; return 1; }
TMPD=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/mac-agent-hygiene.XXXXXX") || { echo "mktemp failed" >&2; exit 2; }
trap '/bin/rm -rf "$TMPD"' EXIT

# ---------- enumerators (shared by status, plan and the candidate list) ----------
# Is $1 a place agent worktrees live? A direct child of HYG_WT_ROOT whose name matches HYG_WT_GLOB, or
# a path at most HYG_WT_DEPTH levels deep under a top-level dir listed in HYG_WT_NESTED (card SIDmENpf:
# phase sessions put them under ~/code/wt/{sup,ref,pipe}-*/..., 163 GB the direct-child scan never saw;
# card uO9PFYg8: ~/code/_worktrees/<card>/, 21 GB in 62 linked worktrees, the same gap).
# A human's own ~/code/project/feature worktree stays out of scope.
wt_in_scope(){ local rel top slashes n
  case "$1" in "$HYG_WT_ROOT"/*) ;; *) return 1;; esac
  rel="${1#"$HYG_WT_ROOT"/}"; top="${rel%%/*}"
  slashes="${rel//[!\/]/}"; [ $(( ${#slashes} + 1 )) -le "$HYG_WT_DEPTH" ] || return 1
  if [ "$rel" = "$top" ]; then case "$top" in $HYG_WT_GLOB) return 0;; esac; fi
  for n in $HYG_WT_NESTED; do [ "$top" = "$n" ] && [ "$rel" != "$top" ] && return 0; done
  return 1; }
# Linked worktrees only (.git is a FILE); a full clone's .git DIR is pruned, never listed.
list_worktrees(){ local g d
  [ -d "$HYG_WT_ROOT" ] || return 0
  /usr/bin/find "$HYG_WT_ROOT" -mindepth 2 -maxdepth $((HYG_WT_DEPTH+1)) \( -type d \( -name .git -o -name node_modules \) -prune \) \
      -o \( -type f -name .git -print \) 2>/dev/null | /usr/bin/sort |
  while IFS= read -r g; do d="${g%/.git}"; wt_in_scope "$d" && printf '%s\n' "$d"; done; }
list_clones(){ [ -d "$HYG_PLUGIN_CACHE" ] && /usr/bin/find "$HYG_PLUGIN_CACHE" -maxdepth 1 -mindepth 1 -type d -name 'temp_git_*' 2>/dev/null | /usr/bin/sort; }
list_profiles(){ local p; for p in $HYG_PW_GLOB; do [ -d "$p" ] && printf '%s\n' "$p"; done; }
# Directories a human does not edit — dependency trees, VCS internals, build output. Pruned from the
# recency walk (card ugCwRX0v): a file under node_modules is not a human touch, and walking every idle
# worktree's node_modules is what kept the first scheduled run in plan for >50 min (355 worktrees).
WT_RECENCY_PRUNE=( .git node_modules .venv venv Pods build DerivedData )
wt_recently_touched(){  # any regular file (outside the pruned dirs) newer than the age → touched
  local n expr=()
  for n in "${WT_RECENCY_PRUNE[@]}"; do expr+=( -name "$n" -o ); done
  unset 'expr[${#expr[@]}-1]'
  [ -n "$(/usr/bin/find "$1" \( "${expr[@]}" \) -prune -o -type f -mtime -"$HYG_WT_AGE_DAYS" -print -quit 2>/dev/null)" ] ||
  [ -n "$(/usr/bin/find "$1" -maxdepth 0 -mtime -"$HYG_WT_AGE_DAYS" 2>/dev/null)" ]; }

# ---------- eligibility (the SAME function decides in plan and in apply) ----------
REASON=""
check_derived(){ [ "$(dirname "$1")" = "$HYG_DERIVED_DATA" ] || { REASON=outside-derived-data; return 1; }
  xcode_building && { REASON=xcode-building; return 1; }; REASON=regenerable-build-output; return 0; }
check_clone(){ [ "$(dirname "$1")" = "$HYG_PLUGIN_CACHE" ] || { REASON=outside-plugin-cache; return 1; }
  case "$(basename "$1")" in temp_git_*) ;; *) REASON=not-a-temp-clone; return 1;; esac
  [ -n "$(/usr/bin/find "$1" -maxdepth 0 -mmin +"$HYG_PLUGIN_CLONE_MIN_AGE_MIN" 2>/dev/null)" ] || { REASON=younger-than-24h; return 1; }
  REASON=leftover-install-clone; return 0; }
check_pwcache(){ local p="$1" prof sub ok=1
  while IFS= read -r prof; do
    case "$p" in "$prof"/*) sub="${p#"$prof"/}"
      for a in "${PW_CACHE_ALLOWLIST[@]}"; do [ "$sub" = "$a" ] && ok=0; done
      case "$sub" in BrowserMetrics*) [ "$(dirname "$sub")" = . ] && ok=0;; esac
      [ $ok = 0 ] || { REASON=not-in-cache-allowlist; return 1; }
      [ -L "$prof/SingletonLock" ] && { REASON=profile-has-singleton-lock; return 1; }
      inuse "$prof" && { REASON=profile-in-use; return 1; }
      REASON=regenerable-browser-cache; return 0;; esac
  done < <(list_profiles); REASON=not-inside-a-profile; return 1; }
check_model(){ local m; for m in $HYG_MODEL_CACHES; do
    [ "$1" = "${m%/}" ] || continue
    inuse "$1" && { REASON=in-use; return 1; }
    [ -n "$(/usr/bin/find "$1" -maxdepth 0 -mtime +"$HYG_MODEL_CACHE_AGE_DAYS" 2>/dev/null)" ] || { REASON=used-recently; return 1; }
    REASON=re-downloadable-model-cache; return 0; done
  REASON=not-a-listed-model-cache; return 1; }
# Every subject in file $1 equals a headline in file $2, or starts with a headline gh truncated ("…").
subjects_all_in(){ local s p pp hit
  while IFS= read -r s; do hit=1
    while IFS= read -r p; do [ -n "$p" ] || continue
      [ "$s" = "$p" ] && { hit=0; break; }
      case "$p" in *…) ;; *) continue;; esac
      pp="${p%…}"; pp="${pp%"${pp##*[! ]}"}"                       # drop the ellipsis and trailing blanks
      [ ${#pp} -ge 20 ] || continue                                   # never match on a stub prefix
      case "$s" in "$pp"*) hit=0; break;; esac
    done < "$2"
    [ $hit = 0 ] || return 1
  done < "$1"; return 0; }
# A rebased / force-pushed branch: its MERGED PR's head SHA is not our HEAD, but every commit we hold
# that no remote has must appear among the PR's commits by subject. Any doubt (no commits, gh failure,
# one subject without a match) ⇒ 1 ⇒ KEEP.
merged_pr_commits_match(){ local d="$1" repo="$2" f="$3" b="$4" ls="$TMPD/local-subjects" rb ro rn pf
  "$GIT" -C "$d" log --format=%s HEAD --not --remotes > "$ls" 2>/dev/null || return 1
  [ -s "$ls" ] || return 1
  [ "$(/usr/bin/wc -l < "$ls")" -le 200 ] || return 1
  while read -r rb ro rn; do
    [ "$rb" = "$b" ] && [ -n "$rn" ] || continue
    case "$rn" in *[!0-9]*) continue;; esac
    pf="$f.pr$rn"
    [ -f "$pf" ] || "$GH" pr view "$rn" --repo "$repo" --json commits --jq '.commits[].messageHeadline' > "$pf" 2>/dev/null || : > "$pf"
    subjects_all_in "$ls" "$pf" && return 0
  done < "$f"
  return 1; }
# ---------- agent scaffolding (card d9GJrXfc) ----------
# Untracked files an agent session writes into its own worktree: the phase prompt and a QA evidence
# folder. Fixed in code on purpose, exact shapes only, never a broad glob. A worktree whose ONLY dirt is
# these is not "uncommitted work": apply archives them (wt_archive_scaffold) and then removes the tree.
#   PROMPT.md                  top level only, exact case
#   docs/qa/<card>/<file>      <card> = a Trello shortLink THIS worktree declares (wt_declared_ids): the
#                              <id> of its branch `card/<id>-...`, or an <id> token of its folder name.
#                              A folder name that only looks like an id (docs/qa/database/) is real work.
# ASCII letters spelled out: bash 3.2 ranges ([a-z]) follow the locale's collation.
WT_LOW=abcdefghijklmnopqrstuvwxyz; WT_UP=ABCDEFGHIJKLMNOPQRSTUVWXYZ; WT_DIG=0123456789
wt_card_id(){  # 0 = $1 has the shape of a Trello shortLink and is not an ordinary word or a number
  [ ${#1} -eq 8 ] || return 1
  case "$1" in *[!"$WT_LOW$WT_UP$WT_DIG"]*) return 1;; esac
  case "$1" in *[!"$WT_LOW"]*) ;; *) return 1;; esac               # database, research, payments
  case "$1" in *[!"$WT_UP"]*) ;; *) return 1;; esac                # FEATURES
  case "$1" in *[!"$WT_DIG"]*) ;; *) return 1;; esac               # 20261114 (a date in a folder name)
  case "$1" in ["$WT_UP"]*) case "${1#?}" in *[!"$WT_LOW"]*) ;; *) return 1;; esac;; esac   # Overview
  return 0; }
WT_IDS=""
wt_declared_ids(){ local d="$1" b t parts
  WT_IDS=""
  b=$("$GIT" -C "$d" symbolic-ref -q --short HEAD 2>/dev/null)
  case "$b" in card/?*) t="${b#card/}"; t="${t%%-*}"; wt_card_id "$t" && WT_IDS=" $t";; esac
  IFS='-_.' read -r -a parts <<< "${d##*/}"
  for t in ${parts[@]+"${parts[@]}"}; do wt_card_id "$t" && WT_IDS="$WT_IDS $t"; done
  WT_IDS="$WT_IDS "; }
wt_scaffold_path(){ local c
  [ "$1" = PROMPT.md ] && return 0
  case "$1" in docs/qa/*/*) ;; *) return 1;; esac
  case "$1" in */) return 1;; esac                      # a nested repo / dir entry is never scaffolding
  c="${1#docs/qa/}"; c="${c%%/*}"
  wt_card_id "$c" || return 1
  case "$WT_IDS" in *" $c "*) return 0;; esac           # the id this worktree declares, nothing else
  return 1; }
# Called only when `git status --porcelain` is non-empty. 0 = every entry is an untracked scaffold path
# (the NUL list is left in $TMPD/scaffold-list for apply); 1 = keep, REASON says why:
#   dirty-uncommitted-work  any tracked change, staged or not (rescue doctrine: it may be the only copy),
#                           or any untracked file outside the scaffold shapes (same reason as before)
#   git-status-failed       the second, file-level read failed or listed nothing
SCAFFOLD=""; SCAFFOLD_TGZ=""
wt_dirt_scaffold_only(){ local d="$1" e other=0 z="$TMPD/status.z" list="$TMPD/scaffold-list"
  : > "$list"
  "$GIT" -C "$d" status --porcelain=v1 -z --untracked-files=all > "$z" 2>/dev/null || { REASON=git-status-failed; return 1; }
  wt_declared_ids "$d"
  while IFS= read -r -d '' e; do
    case "$e" in '?? '?*) ;; *) REASON=dirty-uncommitted-work; return 1;; esac
    wt_scaffold_path "${e#\?\? }" || other=1
    printf '%s\0' "${e#\?\? }" >> "$list"
  done < "$z"
  [ -s "$list" ] || { REASON=git-status-failed; return 1; }        # dirty a moment ago, nothing now: doubt ⇒ keep
  [ $other = 0 ] || { REASON=dirty-uncommitted-work; return 1; }
  return 0; }
# Copy the scaffold files of $1 (listed in $TMPD/scaffold-list) to a dated tarball under
# HYG_SCAFFOLD_ARCHIVE and verify every path is in it. Nothing is deleted here; SCAFFOLD_TGZ names it.
wt_archive_scaffold(){ local d="$1" list="$TMPD/scaffold-list" dir tgz p
  SCAFFOLD_TGZ=""
  [ -s "$list" ] || return 1
  dir="$HYG_SCAFFOLD_ARCHIVE/$(/bin/date +%F)"
  /bin/mkdir -p "$dir" 2>/dev/null || return 1
  tgz="$dir/$(printf '%s' "${d#"$HYG_WT_ROOT"/}" | /usr/bin/tr -c 'A-Za-z0-9._-' _)-$(/bin/date +%H%M%S)-$$.tar.gz"
  /usr/bin/tar -czf "$tgz" -C "$d" --null -T "$list" 2>>"$HYG_LOG" || { /bin/rm -f "$tgz"; return 1; }
  /usr/bin/tar -tzf "$tgz" > "$TMPD/scaffold-listed" 2>/dev/null || { /bin/rm -f "$tgz"; return 1; }
  while IFS= read -r -d '' p; do
    /usr/bin/grep -qxF -- "$p" "$TMPD/scaffold-listed" || { /bin/rm -f "$tgz"; return 1; }
  done < "$list"
  SCAFFOLD_TGZ="$tgz"; log "archived scaffold of $d to $tgz"
  return 0; }
# Delete exactly the archived files so the plain `git worktree remove` (never --force) can run; git
# itself refuses if anything else is left.
wt_delete_scaffold(){ local d="$1" p
  while IFS= read -r -d '' p; do /bin/rm -f -- "$d/$p" || return 1; done < "$TMPD/scaffold-list"
  return 0; }
# The remove failed after the delete: put every file back from the tarball just written (contents, mode,
# mtime; an existing file is never overwritten) and the folder's own mtime, so a refusal leaves the kept
# tree as it was. 1 = something is still missing; the log names the tarball that holds it.
wt_restore_scaffold(){ local d="$1" ref="$2" p miss=0
  [ -n "$SCAFFOLD_TGZ" ] && [ -d "$d" ] || { log "RESTORE FAILED for $d: scaffold is in ${SCAFFOLD_TGZ:-<no archive>}"; return 1; }
  /usr/bin/tar -xpkzf "$SCAFFOLD_TGZ" -C "$d" 2>>"$HYG_LOG"
  while IFS= read -r -d '' p; do [ -e "$d/$p" ] || miss=1; done < "$TMPD/scaffold-list"
  [ -e "$ref" ] && /usr/bin/touch -r "$ref" "$d" 2>/dev/null
  [ $miss = 0 ] || { log "RESTORE FAILED for $d: scaffold is in $SCAFFOLD_TGZ"; return 1; }
  log "remove failed, scaffold of $d restored from $SCAFFOLD_TGZ"; return 0; }

check_worktree(){ local d="$1" b h repo f st rb ro rn gd cdir
  SCAFFOLD=""
  wt_in_scope "$d" || { REASON=outside-worktree-scope; return 1; }
  [ -f "$d/.git" ] || { REASON=not-a-linked-worktree; return 1; }        # a full clone has a .git DIR — left alone
  gd=$("$GIT" -C "$d" rev-parse --path-format=absolute --git-dir 2>/dev/null)
  cdir=$("$GIT" -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
  [ -n "$gd" ] && [ "$gd" != "$cdir" ] || { REASON=not-a-linked-worktree; return 1; }   # submodule / separate git-dir
  # `git worktree lock` is the owner's explicit "do not remove" (the `locked` line of `git worktree list
  # --porcelain` is this file). Kept before any other rule, so apply never touches a locked tree's files.
  [ -e "$gd/locked" ] && { REASON=locked; return 1; }
  wt_recently_touched "$d" && { REASON=touched-recently; return 1; }
  cwd_inside "$d" && { REASON=a-process-is-inside; return 1; }
  st=$("$GIT" -C "$d" status --porcelain 2>/dev/null) || { REASON=git-status-failed; return 1; }
  if [ -n "$st" ]; then wt_dirt_scaffold_only "$d" || return 1; SCAFFOLD=1; fi   # only agent scaffolding ⇒ go on
  h=$("$GIT" -C "$d" rev-parse HEAD 2>/dev/null) || { REASON=no-head; return 1; }
  if [ -n "$("$GIT" -C "$d" branch -r --contains "$h" 2>/dev/null | /usr/bin/head -1)" ]; then REASON=pushed; return 0; fi
  if [ "$HYG_WT_MERGED_PR_CHECK" = 1 ] && [ -n "$GH" ]; then
    b=$("$GIT" -C "$d" rev-parse --abbrev-ref HEAD 2>/dev/null)
    repo=$("$GIT" -C "$d" remote get-url origin 2>/dev/null | /usr/bin/sed -E 's#.*github.com[:/]##; s#\.git$##')
    if [ -n "$repo" ]; then
      f="$TMPD/$(echo "$repo" | tr / _)"
      [ -f "$f" ] || "$GH" pr list --repo "$repo" --state merged --limit 3000 --json headRefName,headRefOid,number \
          --jq '.[] | "\(.headRefName) \(.headRefOid) \(.number)"' > "$f" 2>/dev/null || : > "$f"   # gh failure ⇒ empty ⇒ KEEP
      while read -r rb ro rn; do [ "$rb" = "$b" ] && [ "$ro" = "$h" ] && { REASON=merged-pr-head; return 0; }; done < "$f"
      if [ -n "$b" ] && [ "$b" != HEAD ] && merged_pr_commits_match "$d" "$repo" "$f" "$b"; then REASON=merged-pr-commits; return 0; fi
    fi
  fi
  REASON=unpushed-commits; return 1; }

# ---------- tool caches (card FizQP9rq): the tool prunes its own cache, we never rm -rf it ----------
TC_TOOL=""; TC_BIN=""; TC_MODE=""
tool_bin(){  # $1 = tool name, $2 = explicit override → absolute path of an executable, or fail
  local c
  if [ -n "$2" ]; then [ -x "$2" ] && { printf '%s' "$2"; return 0; }; return 1; fi
  for c in "$(command -v "$1" 2>/dev/null)" "$HOME/.local/bin/$1" "$HOME/.cargo/bin/$1" /opt/homebrew/bin/"$1" /usr/local/bin/"$1"; do
    [ -n "$c" ] && [ -x "$c" ] && { printf '%s' "$c"; return 0; }
  done; return 1; }
# Is the tool running? `pgrep -x npm` is blind to npm: it runs as `node …/npm-cli.js install` (or a title like
# `npm run w`), never as a process named npm (CTO review 6157912942). So read the FULL command line of every
# process: skip leading interpreters/flags (node, bash, env …), and if the program or script is npm / npx /
# npm-cli.js it counts, unless its verb is `exec`/`x`: `npm exec <mcp-server>` is a long-lived launcher that
# is always up on an agent Mac and holds no cache lock, so it is covered by tool_cache_active (recent writes)
# instead. `claude -p "…npm test…"` is not npm (its first word is claude). A native binary (uv) matches -x.
tool_running(){ local t="$1"
  /usr/bin/pgrep -qx "$t" && return 0
  [ "$t" = npm ] || return 1
  /bin/ps -axww -o command= 2>/dev/null | /usr/bin/awk '
    function base(x){ sub(/.*\//,"",x); return x }
    { i=1; while (i<=NF && (base($i) ~ /^(node|nodejs|bash|sh|zsh|env)$/ || $i ~ /^-/)) i++
      if (i>NF || base($i) !~ /^(npm|npx|npm-cli\.js|npx-cli\.js)$/) next
      v=""; for (j=i+1;j<=NF;j++) if ($j !~ /^-/) { v=$j; break }
      if (v=="exec" || v=="x" || base($i) ~ /^npx/) next
      found=1; exit }
    END { exit found?0:1 }'; }
# A cache that was written to a moment ago has a live writer (an `npx`/`npm exec` fetching, an install whose
# process we could not see): leave it. HYG_TC_IDLE_MIN minutes (default 10); 0 disables the check.
tool_cache_active(){ local m="${HYG_TC_IDLE_MIN:-10}"
  [ "$m" -gt 0 ] 2>/dev/null || return 1
  [ -n "$(/usr/bin/find "$1" -type f -mmin "-$m" -print -quit 2>/dev/null)" ]; }
check_toolcache(){ local p="$1"
  TC_TOOL=""; TC_BIN=""; TC_MODE=""
  case "$p" in
    "$HYG_UV_CACHE") TC_TOOL=uv; TC_BIN=$(tool_bin uv "${HYG_UV:-}");;
    "$HYG_NPM_CACHE") TC_TOOL=npm; TC_BIN=$(tool_bin npm "${HYG_NPM:-}");;
    *) REASON=not-a-listed-tool-cache; return 1;; esac
  [ -d "$p" ] || { REASON=missing; return 1; }
  [ -n "$TC_BIN" ] || { REASON="$TC_TOOL-not-found"; return 1; }
  tool_running "$TC_TOOL" && { REASON="$TC_TOOL-is-running"; return 1; }
  tool_cache_active "$p" && { REASON="$TC_TOOL-cache-active"; return 1; }
  if [ "$DISK_LOW" = 1 ] && ! inuse "$p"; then TC_MODE=clean; REASON=low-disk-full-clean
  else TC_MODE=prune; REASON=prune-unused-size-is-upper-bound; fi
  return 0; }

check_item(){ # category path → 0 removable (REASON=why) / 1 keep (REASON=why)
  case "$2" in "$HOME"/*) ;; *) REASON=outside-home; return 1;; esac
  has_dot_component "$2" && { REASON=dot-component-in-path; return 1; }
  if [ "$1" = worktrees ]; then
    check_worktree "$2" || return 1
    [ -z "$SCAFFOLD" ] || REASON="$REASON-scaffold-only"; return 0; fi   # removable once its scaffolding is archived
  case "$1" in
    derived-data) check_derived "$2";; plugin-clones) check_clone "$2";; browser-caches) check_pwcache "$2";;
    model-caches) check_model "$2";; tool-caches) check_toolcache "$2";; *) REASON=unknown-category; return 1;; esac; }

# ---------- candidates ----------
candidates(){  # category<TAB>path
  local d p prof a
  [ -d "$HYG_DERIVED_DATA" ] && for d in "$HYG_DERIVED_DATA"/*; do [ -e "$d" ] && printf 'derived-data\t%s\n' "$d"; done
  list_clones | while IFS= read -r d; do printf 'plugin-clones\t%s\n' "$d"; done
  list_profiles | while IFS= read -r prof; do
    for a in "${PW_CACHE_ALLOWLIST[@]}"; do [ -e "$prof/$a" ] && printf 'browser-caches\t%s\n' "$prof/$a"; done
    for p in "$prof"/BrowserMetrics*; do [ -e "$p" ] && printf 'browser-caches\t%s\n' "$p"; done
  done
  for d in $HYG_MODEL_CACHES; do [ -d "$d" ] && printf 'model-caches\t%s\n' "${d%/}"; done
  [ -d "$HYG_UV_CACHE" ] && printf 'tool-caches\t%s\n' "$HYG_UV_CACHE"
  [ -d "$HYG_NPM_CACHE" ] && printf 'tool-caches\t%s\n' "$HYG_NPM_CACHE"
  list_worktrees | while IFS= read -r d; do printf 'worktrees\t%s\n' "$d"; done
}

plan(){ local cat p k prev="" n=0 r=0 t0=$SECONDS kr="$TMPD/keep-reasons" why
  # One log line per category as it finishes (card ugCwRX0v), so a slow or stuck plan is visible
  # from `log_tail` / hygiene_status instead of a silent gap after "=== scheduled run".
  # Kept items name WHY (card FizQP9rq): "keeps: touched-recently=96 unpushed-commits=14".
  plan_mark(){ [ -n "$prev" ] || return 0
    why=$(/usr/bin/sort "$kr" 2>/dev/null | /usr/bin/uniq -c | /usr/bin/awk '{printf " %s=%s",$2,$1}')
    log "plan: $prev $n candidates ($r remove) in $((SECONDS-t0))s${why:+; keeps:$why}"; : > "$kr"; }
  : > "$kr"
  while IFS=$'\t' read -r cat p; do
    [ -n "$p" ] || continue
    if [ "$cat" != "$prev" ]; then plan_mark; prev="$cat"; n=0; r=0; t0=$SECONDS; fi
    n=$((n+1)); k=$(kb "$p"); [ -n "$k" ] || k=0
    if check_item "$cat" "$p"; then r=$((r+1)); emit "$cat" remove "$k" "$REASON" "$p"; else emit "$cat" keep "$k" "$REASON" "$p"; echo "$REASON" >> "$kr"; fi
  done < <(candidates)
  plan_mark
}

remove_item(){ local cat="$1" p="$2" common
  if [ "$cat" = worktrees ]; then
    common=$("$GIT" -C "$p" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
    if [ -n "$SCAFFOLD" ]; then
      wt_archive_scaffold "$p" || { log "scaffold archive failed, kept $p"; return 1; }
      /usr/bin/touch -r "$p" "$TMPD/wt-mtime" 2>/dev/null
      # archive → delete → remove is not atomic: any failure after the archive puts the files back
      if ! wt_delete_scaffold "$p" || ! "$GIT" -C "$p" worktree remove "$p" >>"$HYG_LOG" 2>&1; then
        wt_restore_scaffold "$p" "$TMPD/wt-mtime"; return 1; fi
    else "$GIT" -C "$p" worktree remove "$p" >>"$HYG_LOG" 2>&1 || return 1; fi
    [ -n "$common" ] && "$GIT" --git-dir="$common" worktree prune >/dev/null 2>&1
  elif [ "$cat" = tool-caches ]; then
    # check_item just ran for this path, so TC_TOOL / TC_BIN / TC_MODE are current. The tool does the
    # removing; its output goes to the log. Never an rm -rf of the cache directory.
    case "$TC_TOOL:$TC_MODE" in
      uv:clean)   UV_CACHE_DIR="$p" "$TC_BIN" cache clean >>"$HYG_LOG" 2>&1 || return 1;;
      uv:prune)   UV_CACHE_DIR="$p" "$TC_BIN" cache prune >>"$HYG_LOG" 2>&1 || return 1;;
      npm:clean)  "$TC_BIN" cache clean --force --cache "$p" >>"$HYG_LOG" 2>&1 || return 1;;
      npm:prune)  "$TC_BIN" cache verify --cache "$p" >>"$HYG_LOG" 2>&1 || return 1;;
      *) return 1;; esac
  else /bin/rm -rf -- "$p" || return 1; fi; return 0; }

apply(){ local file="$1" cat p k a freed=0 n=0 refused=0
  [ -f "$file" ] || { echo "apply: plan file not found" >&2; exit 2; }
  while IFS=$'\t' read -r cat p; do
    [ -n "$p" ] || continue
    if check_item "$cat" "$p"; then k=$(kb "$p"); [ -n "$k" ] || k=0
      if remove_item "$cat" "$p"; then
        if [ "$cat" = tool-caches ]; then a=$(kb "$p"); [ -n "$a" ] || a=0; k=$((k-a)); [ $k -ge 0 ] || k=0; fi   # freed = before - after
        emit "$cat" removed "$k" "$REASON" "$p"; log "removed [$cat] $((k/1024))MB $REASON $p"; freed=$((freed+k)); n=$((n+1))
      else emit "$cat" refused "$k" remove-failed "$p"; refused=$((refused+1)); fi
    else emit "$cat" refused 0 "$REASON" "$p"; refused=$((refused+1)); fi
  done < "$file"
  log "apply done: $n removed, ~$((freed/1024))MB freed, $refused refused"
  emit summary done "$freed" "removed=$n refused=$refused" "$(dfree) free"
}

status(){ local prof lock=0 inu=0 nprof=0 d stale=0 total=0
  printf 'disk_free\t%s\ndisk_used_pct\t%s\n' "$(dfree)" "$(dpct)"
  printf 'derived_data_kb\t%s\n' "$( [ -d "$HYG_DERIVED_DATA" ] && kb "$HYG_DERIVED_DATA" || echo 0)"
  printf 'plugin_clones\t%s\n' "$(list_clones | /usr/bin/wc -l | tr -d ' ')"
  while IFS= read -r prof; do [ -n "$prof" ] || continue; nprof=$((nprof+1)); [ -L "$prof/SingletonLock" ] && lock=$((lock+1)); inuse "$prof" && inu=$((inu+1)); done < <(list_profiles)
  printf 'browser_profiles\t%s\nbrowser_profiles_locked\t%s\nbrowser_profiles_in_use\t%s\n' "$nprof" "$lock" "$inu"
  while IFS= read -r d; do [ -n "$d" ] || continue; total=$((total+1)); wt_recently_touched "$d" || stale=$((stale+1)); done < <(list_worktrees)
  printf 'worktrees_total\t%s\nworktrees_idle_over_%sd\t%s\n' "$total" "$HYG_WT_AGE_DAYS" "$stale"
  printf 'disk_low\t%s\nlow_threshold_gb\t%s\nworktree_age_days_effective\t%s\n' "$([ "$DISK_LOW" = 1 ] && echo yes || echo no)" "$HYG_LOW_GB" "$HYG_WT_AGE_DAYS"
  printf 'uv_cache_kb\t%s\nnpm_cache_kb\t%s\n' "$( [ -d "$HYG_UV_CACHE" ] && kb "$HYG_UV_CACHE" || echo 0)" "$( [ -d "$HYG_NPM_CACHE" ] && kb "$HYG_NPM_CACHE" || echo 0)"
  printf 'xcode_building\t%s\n' "$(xcode_building && echo yes || echo no)"
  printf 'gh\t%s\ngit\t%s\n' "${GH:-not-found}" "$GIT"
  printf 'cleanup_period_days\t%s\n' "$(/usr/bin/grep -o '"cleanupPeriodDays": *[0-9]*' "$HOME/.claude/settings.json" 2>/dev/null | /usr/bin/grep -o '[0-9]*$' || echo default-30)"
  printf 'launchagent\t%s\n' "$(/bin/launchctl print "gui/$(id -u)/com.msapps.mac-agent-hygiene" >/dev/null 2>&1 && echo loaded || echo not-loaded)"
  printf 'log\t%s\n' "$HYG_LOG"
  [ -f "$HYG_LOG" ] && /usr/bin/tail -5 "$HYG_LOG" | while IFS= read -r l; do printf 'log_tail\t%s\n' "$l"; done
}

run(){ local pf="$TMPD/plan.tsv"
  log "=== scheduled run"
  plan | /usr/bin/awk -F'\t' '$2=="remove"{print $1"\t"$5}' > "$pf"
  apply "$pf"; }

case "${1:-}" in
  status) status;; plan) plan;; apply) apply "${2:?plan file}";; run) run;;
  *) echo "usage: hygiene.sh status|plan|apply <planfile>|run" >&2; exit 2;;
esac
exit 0
