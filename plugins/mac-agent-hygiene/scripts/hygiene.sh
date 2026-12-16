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
#   model-caches     whole directories listed in HYG_MODEL_CACHES (one path per line), not MODIFIED for HYG_MODEL_CACHE_AGE_DAYS
#                    (directory mtime — a model that is only read is still removed after the window and
#                    re-downloaded on next use; raise the window for models that must stay warm)
#   worktrees        linked git worktrees (.git is a FILE) up to HYG_WT_DEPTH levels under HYG_WT_ROOT:
#                    a direct child matching HYG_WT_GLOB, or anything below a top-level dir named in
#                    HYG_WT_NESTED (one name per line, default "wt" and "_worktrees": ~/code/wt/{sup,ref,pipe}-*/...,
#                    ~/code/_worktrees/...).
#                    No file newer than
#                    HYG_WT_AGE_DAYS, clean, nobody's cwd, and HEAD on a remote ref, or a merged PR for
#                    the branch: exact head SHA, or (rebased / force-pushed heads) every local-only
#                    commit subject matches one of the PR's commits. Dirty / unpushed / in-use: KEPT.
#                    Exception (card d9GJrXfc): dirt that is ONLY untracked agent scaffolding (PROMPT.md,
#                    docs/qa/<card>/... for the card id the worktree's branch or folder declares) is tarred
#                    to HYG_SCAFFOLD_ARCHIVE/<date>/ first, then the tree goes; a failed remove restores it.
#                    A locked worktree (`git worktree lock`) is always kept.
#                    Note: "clean" is `git status --porcelain`, so gitignored files (a local .env,
#                    node_modules) go with the worktree. The branch ref stays — nothing is unrecoverable.
#
# Live phase folders (card wURBXBTk; the same three legs as phase-worktree-cleanup.mjs, card 9X0oxnMt):
# a candidate under HYG_WT_ROOT that its category would remove is KEPT while any folder between it and
# its top-level scan dir (~/code/wt, ~/code/_worktrees, ...) belongs to a running phase:
#   - an `.in-use-by-*` marker file in that folder (this leg also runs on the checkout itself),
#   - a `launch.log` in that folder written within HYG_LIVE_TTL_MIN minutes (default 180 = 3 h),
#   - a process whose cwd is at or under that folder (with or without a launch.log).
# A clean pushed reference clone under a live phase is that phase's working copy: pushed is not dead.
# lsof unable to list cwds (missing, or failing with no output) is UNMEASURED and keeps every candidate
# under HYG_WT_ROOT. cwds are re-read at the start of apply, so a phase started after plan still counts.
# Every removal and every apply refusal is logged with its reason and path.
#
# Config: ~/.config/mac-agent-hygiene/config.env (optional). Environment variables win over the
# config file, so an MCP call can override one value for one run.
# Never sudo. Never /System, /Library, ~/Library/Application Support, keychains, mail, ~/.ssh.
# Every root/cache value is one literal absolute path written strictly below $HOME (root_ok: $HOME, /, an
# ancestor of $HOME, or a path outside $HOME exits 2). A root that resolves elsewhere through a symlink is
# not refused here, but every candidate under it is (path_safe: a component below $HOME is a symlink, or it
# does not resolve to $RHOME/<same relative path>), and only a candidate's resolved physical path is removed.
set -u
umask 077

# ---------- configuration: defaults < config file < environment ----------
VARS="HYG_LOG HYG_DERIVED_DATA HYG_PLUGIN_CACHE HYG_PLUGIN_CLONE_MIN_AGE_MIN HYG_PW_GLOB HYG_MODEL_CACHES HYG_MODEL_CACHE_AGE_DAYS HYG_WT_ROOT HYG_WT_GLOB HYG_WT_NESTED HYG_WT_DEPTH HYG_WT_AGE_DAYS HYG_WT_MERGED_PR_CHECK HYG_SCAFFOLD_ARCHIVE HYG_LIVE_TTL_MIN HYG_GIT HYG_GH HYG_LSOF"
for v in $VARS; do eval "ENV_$v=\"\${$v-}\""; done
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/mac-agent-hygiene/config.env"
# shellcheck disable=SC1090
[ -f "$CONF" ] && . "$CONF"
for v in $VARS; do eval "e=\"\${ENV_$v}\""; [ -n "$e" ] && eval "$v=\"\$e\""; done

NL=$'\n'
unset CDPATH
HYG_LOG="${HYG_LOG:-$HOME/Library/Logs/mac-agent-hygiene.log}"
HYG_DERIVED_DATA="${HYG_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData}"
HYG_PLUGIN_CACHE="${HYG_PLUGIN_CACHE:-$HOME/.claude/plugins/cache}"
HYG_PLUGIN_CLONE_MIN_AGE_MIN="${HYG_PLUGIN_CLONE_MIN_AGE_MIN:-1440}"
HYG_PW_GLOB="${HYG_PW_GLOB:-$HOME/.cache/playwright-*}"
HYG_MODEL_CACHES="${HYG_MODEL_CACHES:-$HOME/.cache/whisper$NL$HOME/.cache/codex-runtimes}"   # one path per line
HYG_MODEL_CACHE_AGE_DAYS="${HYG_MODEL_CACHE_AGE_DAYS:-7}"
HYG_WT_ROOT="${HYG_WT_ROOT:-$HOME/code}"
HYG_WT_GLOB="${HYG_WT_GLOB:-*wt-*}"
HYG_WT_NESTED="${HYG_WT_NESTED-wt${NL}_worktrees}"   # one name per line; set to "" to scan direct children only
HYG_WT_DEPTH="${HYG_WT_DEPTH:-3}"
HYG_WT_AGE_DAYS="${HYG_WT_AGE_DAYS:-7}"
HYG_WT_MERGED_PR_CHECK="${HYG_WT_MERGED_PR_CHECK:-1}"
HYG_SCAFFOLD_ARCHIVE="${HYG_SCAFFOLD_ARCHIVE:-${XDG_STATE_HOME:-$HOME/.local/state}/mac-agent-hygiene/scaffold-archive}"; HYG_SCAFFOLD_ARCHIVE="${HYG_SCAFFOLD_ARCHIVE%/}"
HYG_LIVE_TTL_MIN="${HYG_LIVE_TTL_MIN:-180}"   # a launch.log newer than this marks a phase folder live
# lsof by absolute path only (never PATH): macOS ships /usr/sbin/lsof, Linux distros /usr/bin/lsof. Neither
# present leaves the default pointing at a missing file, which load_cwds reads as UNMEASURED (fail closed).
if [ -z "${HYG_LSOF:-}" ]; then HYG_LSOF=/usr/sbin/lsof; [ -x "$HYG_LSOF" ] || { [ -x /usr/bin/lsof ] && HYG_LSOF=/usr/bin/lsof; }; fi
case "$HYG_WT_AGE_DAYS$HYG_MODEL_CACHE_AGE_DAYS$HYG_PLUGIN_CLONE_MIN_AGE_MIN$HYG_WT_DEPTH$HYG_LIVE_TTL_MIN" in *[!0-9]*) echo "age settings must be integers" >&2; exit 2;; esac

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
dpct(){ /bin/df -h "$DATA_VOL" | /usr/bin/tail -1 | /usr/bin/awk '{print $5}'; }
log(){ echo "$(/bin/date '+%F %T') $*" >> "$HYG_LOG"; }
kb(){ /usr/bin/du -sk "$1" 2>/dev/null | /usr/bin/cut -f1; }
emit(){ printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5"; }   # category action kb reason path
inuse(){ /usr/sbin/lsof +D "$1" >/dev/null 2>&1; }
xcode_building(){ /usr/bin/pgrep -qx xcodebuild || /usr/bin/pgrep -qx Xcode || /usr/bin/pgrep -qx XCBBuildService; }
has_dot_component(){ case "/$1/" in */./*|*/../*) return 0;; esac; return 1; }
# Every process's cwd, read ONCE per plan and again at apply; compared as fixed strings (never as a pattern).
# CWDS_P holds "pid<TAB>cwd" lines. lsof exits 1 when it could not read some processes but still lists
# the rest (that is measured); missing, any other exit, or exit 1 with no output is UNMEASURED.
CWDS=""; CWDS_P=""; CWDS_STATE=""   # state: "" not read yet / ok / unmeasured
load_cwds(){ local out rc
  [ -n "$CWDS_STATE" ] && return 0
  if [ -x "$HYG_LSOF" ]; then out=$("$HYG_LSOF" -n -P -d cwd -Fpn 2>/dev/null); rc=$?; else out=""; rc=127; fi
  if [ "$rc" = 0 ] || { [ "$rc" = 1 ] && [ -n "$out" ]; }; then
    CWDS_P=$(printf '%s\n' "$out" | /usr/bin/awk '/^p/{p=substr($0,2); next} /^n/ && p!=""{print p "\t" substr($0,2)}')
    CWDS=$(printf '%s\n' "$CWDS_P" | /usr/bin/awk -F'\t' 'NF>=2{print substr($0, index($0,"\t")+1)}')
    CWDS_STATE=ok
  else CWDS=""; CWDS_P=""; CWDS_STATE=unmeasured; fi; }
cwd_inside(){ local c; load_cwds
  while IFS= read -r c; do [ -n "$c" ] || continue; [ "$c" = "$1" ] && return 0; case "$c" in "$1"/*) return 0;; esac; done <<< "$CWDS"; return 1; }
# pid of the first process whose cwd is at or under $1 (fixed-string compare), or nothing.
cwd_pid_under(){ load_cwds
  printf '%s\n' "$CWDS_P" | /usr/bin/awk -F'\t' -v d="$1" 'NF>=2 { c=substr($0, index($0,"\t")+1); if (c==d || index(c, d "/")==1) { print $1; exit } }'; }
TMPD=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/mac-agent-hygiene.XXXXXX") || { echo "mktemp failed" >&2; exit 2; }
trap '/bin/rm -rf -- "$TMPD"' EXIT

# ---------- config values are literal data (0.1.12 hardening) ----------
# Every root and cache value is a single absolute path: never globbed, never word-split. A list
# (HYG_MODEL_CACHES, HYG_WT_NESTED) holds one entry per line. A value that is $HOME, "/", an ancestor of
# $HOME, or that resolves on disk to one of those, stops the run (exit 2) before anything is listed.
CANON=""
canon(){ local v="$1"   # squeeze repeated slashes, drop trailing ones: "/" and "//" become ""
  while :; do case "$v" in *//*) v="${v%%//*}/${v#*//}";; *) break;; esac; done
  while :; do case "$v" in */) v="${v%/}";; *) break;; esac; done
  CANON="$v"; }
has_glob(){ case "$1" in *'*'*|*'?'*|*'['*) return 0;; esac; return 1; }
phys_dir(){ (cd -P -- "$1" 2>/dev/null && pwd -P); }
CFG_ERR=0
cfg_bad(){ CFG_ERR=1; echo "mac-agent-hygiene: config: $*" >&2; log "config refused: $*"; }
cfg_warn(){ echo "mac-agent-hygiene: config: $*" >&2; log "config warning: $*"; }
# $1 = name for messages, $2 = value. 0 = usable root, canonical form in CANON.
root_ok(){ local name="$1" v="$2" r
  case "$v" in *"$NL"*) cfg_bad "$name must be one line"; return 1;; esac
  case "$v" in /*) ;; *) cfg_bad "$name must be an absolute path: $v"; return 1;; esac
  has_glob "$v" && { cfg_bad "$name must be a literal path (no * ? [): $v"; return 1; }
  canon "$v"; v="$CANON"
  has_dot_component "$v" && { cfg_bad "$name must not contain a . or .. component: $v"; return 1; }
  case "$HOME/" in "$v"/*) cfg_bad "$name must be a directory below \$HOME, not \$HOME, / or an ancestor: ${v:-/}"; return 1;; esac
  case "$v" in "$HOME"/?*) ;; *) cfg_bad "$name must be a directory below \$HOME: $v"; return 1;; esac
  if [ -d "$v" ]; then r=$(phys_dir "$v")
    case "$RHOME/" in "$r"/*) cfg_bad "$name resolves to \$HOME, / or an ancestor of \$HOME: $v"; return 1;; esac
  fi
  CANON="$v"; return 0; }
LIST=()
read_list(){ local l ws=$' \t'   # one entry per line; leading blanks dropped, the rest is literal
  LIST=()
  while IFS= read -r l; do l="${l#"${l%%[!$ws]*}"}"; [ -n "$l" ] && LIST+=("$l"); done <<< "$1"; }

# HOME anchors every deletion: an absolute directory other than "/".
case "$HOME" in /*) ;; *) echo "mac-agent-hygiene: HOME must be an absolute path" >&2; exit 2;; esac
canon "$HOME"; HOME="$CANON"
RHOME=$(phys_dir "$HOME")
{ [ -n "$HOME" ] && [ -n "$RHOME" ] && [ "$RHOME" != / ]; } || { echo "mac-agent-hygiene: HOME must be an existing directory other than /" >&2; exit 2; }

root_ok HYG_DERIVED_DATA "$HYG_DERIVED_DATA" && HYG_DERIVED_DATA="$CANON"
root_ok HYG_PLUGIN_CACHE "$HYG_PLUGIN_CACHE" && HYG_PLUGIN_CACHE="$CANON"
root_ok HYG_WT_ROOT "$HYG_WT_ROOT" && HYG_WT_ROOT="$CANON"
# HYG_PW_GLOB: a literal parent directory plus ONE name pattern (* and ? only, at least one other character).
PW_PARENT="${HYG_PW_GLOB%/*}"; PW_PAT="${HYG_PW_GLOB##*/}"
case "$HYG_PW_GLOB" in */*) PW_PARENT="${PW_PARENT:-/}";; *) PW_PARENT="$HYG_PW_GLOB";; esac
if root_ok "HYG_PW_GLOB directory" "$PW_PARENT"; then PW_PARENT="$CANON"
  if [ -z "$PW_PAT" ] || case "$PW_PAT" in *'['*|*"$NL"*) true;; *) false;; esac; then
    cfg_bad "HYG_PW_GLOB must end in one name pattern using only * and ?: $HYG_PW_GLOB"
  elif case "$PW_PAT" in *[!'*?']*) false;; *) true;; esac; then
    cfg_bad "HYG_PW_GLOB name pattern must contain a literal character: $HYG_PW_GLOB"
  fi
fi
MODEL_CACHES=()
read_list "$HYG_MODEL_CACHES"
for m in ${LIST[@]+"${LIST[@]}"}; do
  root_ok "HYG_MODEL_CACHES entry" "$m" || continue
  MODEL_CACHES+=("$CANON")
  case "$CANON" in *' /'*) [ -e "$CANON" ] || cfg_warn "HYG_MODEL_CACHES entry looks like a space-separated list; since 0.1.12 the list is one path per line: $CANON";; esac
done
WT_NESTED=()
read_list "$HYG_WT_NESTED"
for n in ${LIST[@]+"${LIST[@]}"}; do
  case "$n" in */*|.|..) cfg_bad "HYG_WT_NESTED entries are single directory names: $n"; continue;; esac
  has_glob "$n" && { cfg_bad "HYG_WT_NESTED entries are literal names (no * ? [): $n"; continue; }
  case "$n" in *' '*) cfg_warn "HYG_WT_NESTED entry has a space; since 0.1.12 the list is one name per line: $n";; esac
  WT_NESTED+=("$n")
done
case "$HYG_WT_GLOB" in */*|''|*"$NL"*) cfg_bad "HYG_WT_GLOB is one name pattern (no /): $HYG_WT_GLOB";; esac
[ "$CFG_ERR" = 0 ] || { echo "mac-agent-hygiene: refusing to run; fix ${CONF} or the environment" >&2; exit 2; }

# A candidate path is removable only when it is canonical text strictly below $HOME, no component below
# $HOME is a symlink, and it resolves on disk to exactly $RHOME/<the same relative path>. RESOLVED then
# holds that physical path, and only RESOLVED is ever passed to rm.
RESOLVED=""
path_safe(){ local p="$1" rel cur part r parts=()
  RESOLVED=""
  case "$p" in *"$NL"*) REASON=newline-in-path; return 1;; esac
  canon "$p"; [ "$CANON" = "$p" ] || { REASON=non-canonical-path; return 1; }
  case "$p" in "$HOME"/?*) ;; *) REASON=outside-home; return 1;; esac
  has_dot_component "$p" && { REASON=dot-component-in-path; return 1; }
  rel="${p#"$HOME"/}"; cur="$HOME"
  IFS=/ read -r -a parts <<< "$rel"
  for part in ${parts[@]+"${parts[@]}"}; do cur="$cur/$part"; [ -L "$cur" ] && { REASON=symlink-in-path; return 1; }; done
  [ -e "$p" ] || { REASON=missing; return 1; }
  if [ -d "$p" ]; then r=$(phys_dir "$p"); else r=$(phys_dir "${p%/*}"); [ -n "$r" ] && r="$r/${p##*/}"; fi
  { [ -n "$r" ] && [ "$r" = "$RHOME/$rel" ]; } || { REASON=resolves-elsewhere; return 1; }
  RESOLVED="$r"; return 0; }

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
  # shellcheck disable=SC2254  # HYG_WT_GLOB is a name pattern on purpose (validated: no /)
  if [ "$rel" = "$top" ]; then case "$top" in $HYG_WT_GLOB) return 0;; esac; fi
  for n in ${WT_NESTED[@]+"${WT_NESTED[@]}"}; do [ "$top" = "$n" ] && [ "$rel" != "$top" ] && return 0; done
  return 1; }
# Linked worktrees only (.git is a FILE); a full clone's .git DIR is pruned, never listed.
list_worktrees(){ local g d
  [ -d "$HYG_WT_ROOT" ] || return 0
  /usr/bin/find "$HYG_WT_ROOT" -mindepth 2 -maxdepth $((HYG_WT_DEPTH+1)) \( -type d \( -name .git -o -name node_modules \) -prune \) \
      -o \( -type f -name .git -print \) 2>/dev/null | /usr/bin/sort |
  while IFS= read -r g; do d="${g%/.git}"; wt_in_scope "$d" && printf '%s\n' "$d"; done; }
list_clones(){ [ -d "$HYG_PLUGIN_CACHE" ] && /usr/bin/find "$HYG_PLUGIN_CACHE" -maxdepth 1 -mindepth 1 -type d -name 'temp_git_*' 2>/dev/null | /usr/bin/sort; }
# Real directories only (find never follows a symlink and -type d skips one); the pattern is matched by
# find against one name, never expanded by the shell.
list_profiles(){ [ -d "$PW_PARENT" ] && /usr/bin/find "$PW_PARENT" -mindepth 1 -maxdepth 1 -type d -name "$PW_PAT" 2>/dev/null | /usr/bin/sort; }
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
check_model(){ local m; for m in ${MODEL_CACHES[@]+"${MODEL_CACHES[@]}"}; do
    [ "$1" = "$m" ] || continue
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
  while IFS= read -r -d '' p; do path_safe "$d/$p" && /bin/rm -f -- "$RESOLVED" || return 1; done < "$TMPD/scaffold-list"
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

# ---------- live phase folders (card wURBXBTk = the legs of phase-worktree-cleanup.mjs, card 9X0oxnMt) ----------
# Name of the first `.in-use-by-*` marker directly in $1, or nothing.
live_marker(){ local m; for m in "$1"/.in-use-by-*; do [ -e "$m" ] && { printf '%s\n' "${m##*/}"; return 0; }; done; return 1; }
# Why folder $1 is a running phase's, in LIVE_WHY; 1 when it is not. Legs: marker, then a launch.log newer
# than HYG_LIVE_TTL_MIN, then (whether or not a launch.log exists) a process cwd at or under the folder.
live_folder(){ local d="$1" m real pid
  m=$(live_marker "$d") && { LIVE_WHY="$m marker in $d"; return 0; }
  if [ -e "$d/launch.log" ] && [ -n "$(/usr/bin/find "$d/launch.log" -maxdepth 0 -mmin -"$HYG_LIVE_TTL_MIN" 2>/dev/null)" ]; then
    LIVE_WHY="launch.log in $d written < $HYG_LIVE_TTL_MIN min ago"; return 0; fi
  pid=$(cwd_pid_under "$d")
  if [ -z "$pid" ]; then real=$(cd "$d" 2>/dev/null && pwd -P); [ -n "$real" ] && [ "$real" != "$d" ] && pid=$(cwd_pid_under "$real"); fi
  [ -n "$pid" ] && { LIVE_WHY="pid $pid has its cwd in $d"; return 0; }
  return 1; }
# 0 (KEEP, REASON set) when candidate $1 under HYG_WT_ROOT sits in a live phase folder or cannot be
# measured; 1 otherwise (REASON untouched). Folders checked: the candidate itself (marker leg only — a
# process inside it is already `a-process-is-inside`), then every ancestor below its top-level scan dir.
live_phase_keep(){ local p="$1" rel top d m
  case "$p" in "$HYG_WT_ROOT"/*) ;; *) return 1;; esac
  load_cwds
  [ "$CWDS_STATE" = ok ] || { REASON="cwd-unmeasured: $HYG_LSOF could not list process cwds"; return 0; }
  m=$(live_marker "$p") && { REASON="live-phase-folder: $m marker in $p"; return 0; }
  rel="${p#"$HYG_WT_ROOT"/}"; top="$HYG_WT_ROOT/${rel%%/*}"
  d=$(dirname "$p")
  while case "$d" in "$top"/*) true;; *) false;; esac; do
    live_folder "$d" && { REASON="live-phase-folder: $LIVE_WHY"; return 0; }
    d=$(dirname "$d")
  done
  return 1; }

check_item(){ # category path → 0 removable (REASON=why) / 1 keep (REASON=why)
  case "$2" in "$HOME"/*) ;; *) REASON=outside-home; return 1;; esac
  has_dot_component "$2" && { REASON=dot-component-in-path; return 1; }
  path_safe "$2" || return 1                                          # symlink / non-canonical / resolves elsewhere
  if [ "$1" = worktrees ]; then
    check_worktree "$2" || return 1
    [ -z "$SCAFFOLD" ] || REASON="$REASON-scaffold-only"   # removable once its scaffolding is archived
  else case "$1" in
    derived-data) check_derived "$2";; plugin-clones) check_clone "$2";; browser-caches) check_pwcache "$2";;
    model-caches) check_model "$2";; *) REASON=unknown-category; return 1;; esac || return 1
  fi
  # A category said removable: anything under HYG_WT_ROOT still has to clear the live-phase legs.
  live_phase_keep "$2" && return 1
  return 0; }

# ---------- candidates ----------
candidates(){  # category<TAB>path
  local d p prof a
  [ -d "$HYG_DERIVED_DATA" ] && for d in "$HYG_DERIVED_DATA"/*; do [ -e "$d" ] && printf 'derived-data\t%s\n' "$d"; done
  list_clones | while IFS= read -r d; do printf 'plugin-clones\t%s\n' "$d"; done
  list_profiles | while IFS= read -r prof; do
    for a in "${PW_CACHE_ALLOWLIST[@]}"; do [ -e "$prof/$a" ] && printf 'browser-caches\t%s\n' "$prof/$a"; done
    for p in "$prof"/BrowserMetrics*; do [ -e "$p" ] && printf 'browser-caches\t%s\n' "$p"; done
  done
  for d in ${MODEL_CACHES[@]+"${MODEL_CACHES[@]}"}; do [ -d "$d" ] && printf 'model-caches\t%s\n' "$d"; done
  list_worktrees | while IFS= read -r d; do printf 'worktrees\t%s\n' "$d"; done
}

plan(){ local cat p k prev="" n=0 r=0 t0=$SECONDS
  # One log line per category as it finishes (card ugCwRX0v), so a slow or stuck plan is visible
  # from `log_tail` / hygiene_status instead of a silent gap after "=== scheduled run".
  plan_mark(){ [ -n "$prev" ] && log "plan: $prev $n candidates ($r remove) in $((SECONDS-t0))s"; }
  while IFS=$'\t' read -r cat p; do
    [ -n "$p" ] || continue
    if [ "$cat" != "$prev" ]; then plan_mark; prev="$cat"; n=0; r=0; t0=$SECONDS; fi
    n=$((n+1)); k=$(kb "$p"); [ -n "$k" ] || k=0
    if check_item "$cat" "$p"; then r=$((r+1)); emit "$cat" remove "$k" "$REASON" "$p"; else emit "$cat" keep "$k" "$REASON" "$p"; fi
  done < <(candidates)
  plan_mark
}

remove_item(){ local cat="$1" p="$2" common
  path_safe "$p" || return 1                                          # re-checked right before any delete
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
  else /bin/rm -rf -- "$RESOLVED" || return 1; fi; return 0; }   # RESOLVED from the path_safe above

apply(){ local file="$1" cat p k freed=0 n=0 refused=0
  [ -f "$file" ] || { echo "apply: plan file not found" >&2; exit 2; }
  CWDS=""; CWDS_P=""; CWDS_STATE=""   # re-read cwds now: a phase may have started since plan
  while IFS=$'\t' read -r cat p; do
    [ -n "$p" ] || continue
    if check_item "$cat" "$p"; then k=$(kb "$p"); [ -n "$k" ] || k=0
      if remove_item "$cat" "$p"; then emit "$cat" removed "$k" "$REASON" "$p"; log "removed [$cat] $((k/1024))MB reason=$REASON path=$p"; freed=$((freed+k)); n=$((n+1))
      else emit "$cat" refused "$k" remove-failed "$p"; log "refused [$cat] reason=remove-failed path=$p"; refused=$((refused+1)); fi
    else emit "$cat" refused 0 "$REASON" "$p"; log "refused [$cat] reason=$REASON path=$p"; refused=$((refused+1)); fi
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
