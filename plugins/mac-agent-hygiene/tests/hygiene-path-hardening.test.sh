#!/bin/bash
# hygiene-path-hardening.test.sh — 0.1.12 hardening: root and cache values are literal data, and a candidate
# path is removed only where it really lives. Against the REAL scripts/hygiene.sh under /bin/bash (3.2 on
# macOS, what launchd runs; 5.x on Linux):
#
#   R1  a root equal to $HOME (with or without trailing slashes, or via a symlink) stops the run, exit 2
#   R2  a cache value of $HOME//, /, // or one holding * ? [ stops the run, exit 2
#   R3  a list value is one entry per line: a space is part of the path, never a separator
#   R4  a model-cache path with a symlinked component is kept, and apply refuses it
#   R5  default config: a browser-profile path with a symlinked component is kept, and apply refuses it
#   R6  HYG_WT_ROOT equal to $HOME stops the run, exit 2
#   R7  a root or cache entry outside $HOME (a sibling of it, or /tmp-style) stops the run, exit 2, and
#       old data there survives
#   +   known-positive controls (the same fixtures without the defect ARE removed), non-canonical plan
#       lines refused, legacy one-line lists warned about
#
# Nothing here touches the real HOME: HOME, XDG_* and every HYG_* path point inside the fixture. Files
# "outside" live next to the fixture HOME and must survive every case.
# shellcheck disable=SC2015  # ok()/bad() always return 0, so A && ok || bad is safe here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="$HERE/../scripts/hygiene.sh"
for b in /bin/bash /usr/bin/find /usr/bin/du /usr/bin/sort /usr/bin/awk /usr/bin/wc /bin/df /bin/rm /usr/bin/mktemp /usr/bin/cut /usr/bin/tail; do
  [ -x "$b" ] || { echo "SKIP: $b not found"; exit 0; }
done
GITBIN="$(command -v git)" || { echo "SKIP: git not found"; exit 0; }
[ -f "$HYG" ] || { echo "FAIL: $HYG not found"; exit 1; }

FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-path-test.XXXXXX")" || exit 1
FX="$(cd "$FX" && pwd -P)"
trap 'chmod -R u+w "$FX" 2>/dev/null; rm -rf "$FX"' EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config" XDG_STATE_HOME="$FX/home/.local/state"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
OLD=202001010000   # touch -t stamp well past every age window

NOK=0; FAILN=0
ok(){ NOK=$((NOK+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }

# Inert defaults for every category; each case overrides only what it tests.
base_env(){
  unset HYG_DERIVED_DATA HYG_PLUGIN_CACHE HYG_PW_GLOB HYG_MODEL_CACHES HYG_WT_ROOT HYG_WT_GLOB HYG_WT_NESTED HYG_WT_DEPTH
  export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
  export HYG_PW_GLOB="$HOME/pw-none/playwright-*" HYG_MODEL_CACHES="$HOME/mc-none" HYG_WT_ROOT="$HOME/wt-none"
  export HYG_WT_MERGED_PR_CHECK=0 HYG_GH=/usr/bin/false HYG_GIT="$GITBIN"
}
hyg(){ /bin/bash "$HYG" "$@"; }
# A home with ordinary user data that no case may ever remove.
mkhome(){
  mkdir -p "$HOME/Documents" "$HOME/Projects/app" "$HOME/Documents Backup"
  echo keep > "$HOME/Documents/notes.txt"; echo keep > "$HOME/Projects/app/main.c"
  echo keep > "$HOME/Documents Backup/old.txt"
  touch -t "$OLD" "$HOME/Documents" "$HOME/Projects" "$HOME/Documents Backup"
}
home_intact(){ [ -f "$HOME/Documents/notes.txt" ] && [ -f "$HOME/Projects/app/main.c" ]; }
# $1 label, then env assignments: run plan and run with them; expect exit 2, no deletion.
# shellcheck disable=SC2163  # "$@" holds NAME=value words: export them all
expect_refused(){ local label="$1" rc1 rc2; shift
  ( base_env; export "$@"; hyg plan > "$FX/out.tsv" 2> "$FX/err.txt" ); rc1=$?
  ( base_env; export "$@"; hyg run  > /dev/null 2>> "$FX/err.txt" ); rc2=$?
  if [ "$rc1" = 2 ] && [ "$rc2" = 2 ] && [ ! -s "$FX/out.tsv" ] && grep -q 'refusing to run' "$FX/err.txt"; then
    ok "$label: plan and run exit 2 and list nothing"
  else bad "$label: plan rc=$rc1 run rc=$rc2, plan output $(wc -l < "$FX/out.tsv" | tr -d ' ') lines: $(head -c 300 "$FX/err.txt")"; fi
  home_intact && ok "$label: home data intact" || bad "$label: home data was removed"; }
plan_row(){ awk -F'\t' -v c="$1" -v a="$2" -v p="$3" '$1==c && $2==a && $5==p {f=1} END{exit !f}' "$4"; }

mkhome

# ---- R1: a root equal to $HOME ---------------------------------------------------------------------
expect_refused "R1 HYG_DERIVED_DATA=\$HOME"   HYG_DERIVED_DATA="$HOME"
expect_refused "R1 HYG_DERIVED_DATA=\$HOME/"  HYG_DERIVED_DATA="$HOME/"
expect_refused "R1 HYG_DERIVED_DATA=\$HOME//" HYG_DERIVED_DATA="$HOME//"
expect_refused "R1 HYG_PLUGIN_CACHE=\$HOME"   HYG_PLUGIN_CACHE="$HOME"
ln -s "$HOME" "$HOME/home-link"
expect_refused "R1 HYG_DERIVED_DATA = a symlink to \$HOME" HYG_DERIVED_DATA="$HOME/home-link"
expect_refused "R1 HYG_DERIVED_DATA = an ancestor of \$HOME" HYG_DERIVED_DATA="$FX"
rm -f "$HOME/home-link"

# ---- R7: a root outside $HOME (not $HOME, / or an ancestor, just elsewhere) ------------------------------
OUT="$FX/outside"
mkdir -p "$OUT/dd/proj-1" "$OUT/mc" "$OUT/code/wt-x"
echo keep > "$OUT/dd/proj-1/f"; echo keep > "$OUT/mc/model.bin"
touch -t "$OLD" "$OUT/dd/proj-1" "$OUT/dd" "$OUT/mc" "$OUT/code/wt-x" "$OUT/code"
outside_intact(){ [ -f "$OUT/dd/proj-1/f" ] && [ -f "$OUT/mc/model.bin" ] && [ -d "$OUT/code/wt-x" ]; }
expect_refused "R7 HYG_DERIVED_DATA outside \$HOME"  HYG_DERIVED_DATA="$OUT/dd"
expect_refused "R7 HYG_PLUGIN_CACHE outside \$HOME"  HYG_PLUGIN_CACHE="$OUT/dd"
expect_refused "R7 HYG_WT_ROOT outside \$HOME"       HYG_WT_ROOT="$OUT/code"
expect_refused "R7 HYG_MODEL_CACHES entry outside \$HOME" HYG_MODEL_CACHES="$OUT/mc"
expect_refused "R7 HYG_PW_GLOB directory outside \$HOME"  HYG_PW_GLOB="$OUT/playwright-*"
expect_refused "R7 HYG_DERIVED_DATA = /tmp-style path" HYG_DERIVED_DATA="/nonexistent-hygiene-root/dd"
( base_env; export HYG_DERIVED_DATA="$OUT/dd"; hyg plan 2>&1 >/dev/null ) | grep -q 'must be a directory below \$HOME' \
  && ok "R7 the refusal names the outside-home rule" || bad "R7 refusal message does not name the rule"
outside_intact && ok "R7 data outside \$HOME intact" || bad "R7 data outside \$HOME was removed"

# ---- R2: cache values that name $HOME or / or carry a glob ---------------------------------------------
expect_refused "R2 HYG_MODEL_CACHES=\$HOME//" HYG_MODEL_CACHES="$HOME//"
expect_refused "R2 HYG_MODEL_CACHES=\$HOME/*" HYG_MODEL_CACHES="$HOME/*"
expect_refused "R2 HYG_MODEL_CACHES=/"        HYG_MODEL_CACHES="/"
expect_refused "R2 HYG_MODEL_CACHES=//"       HYG_MODEL_CACHES="//"
expect_refused "R2 HYG_MODEL_CACHES=\$HOME/Doc?ments" HYG_MODEL_CACHES="$HOME/Doc?ments"
expect_refused "R2 HYG_MODEL_CACHES relative" HYG_MODEL_CACHES="Documents"
expect_refused "R2 HYG_MODEL_CACHES with ..  " HYG_MODEL_CACHES="$HOME/mc/.."
expect_refused "R2 HYG_PW_GLOB=\$HOME/*"      HYG_PW_GLOB="$HOME/*"
expect_refused "R2 HYG_PW_GLOB=\$HOME/*/x-*"  HYG_PW_GLOB="$HOME/*/x-*"
expect_refused "R2 HYG_PW_GLOB=/*"            HYG_PW_GLOB="/*"

# ---- R3: one entry per line; a space is part of the path -------------------------------------------
( base_env; export HYG_MODEL_CACHES="$HOME/Documents Backup"; hyg plan > "$FX/r3.tsv" 2>"$FX/r3.err" )
if awk -F'\t' -v p="$HOME/Documents" '$5==p {f=1} END{exit f}' "$FX/r3.tsv"; then ok "R3 a spaced value never lists \$HOME/Documents"
else bad "R3 a spaced value lists \$HOME/Documents"; fi
plan_row model-caches remove "$HOME/Documents Backup" "$FX/r3.tsv" && ok "R3 the spaced value is one literal path" \
  || bad "R3 the spaced value was not taken as one path: $(cat "$FX/r3.tsv" "$FX/r3.err")"
( base_env; export HYG_MODEL_CACHES="$HOME/Documents Backup"; hyg run > /dev/null 2>&1 )
[ -f "$HOME/Documents/notes.txt" ] && ok "R3 run kept \$HOME/Documents" || bad "R3 run removed \$HOME/Documents"
[ ! -e "$HOME/Documents Backup" ] && ok "R3 run removed exactly the configured spaced path" || bad "R3 the configured spaced path is still there"
mkdir -p "$HOME/Documents Backup"; echo keep > "$HOME/Documents Backup/old.txt"; touch -t "$OLD" "$HOME/Documents Backup"
# known-positive: a two-line list plans both entries
mkdir -p "$HOME/.cache/whisper" "$HOME/.cache/codex-runtimes"; touch -t "$OLD" "$HOME/.cache/whisper" "$HOME/.cache/codex-runtimes"
( base_env; export HYG_MODEL_CACHES="$HOME/.cache/whisper
  $HOME/.cache/codex-runtimes/"; hyg plan > "$FX/r3b.tsv" 2>/dev/null )
plan_row model-caches remove "$HOME/.cache/whisper" "$FX/r3b.tsv" && plan_row model-caches remove "$HOME/.cache/codex-runtimes" "$FX/r3b.tsv" \
  && ok "R3 a two-line list plans both caches (leading blanks and a trailing / tolerated)" || bad "R3 a two-line list: $(cat "$FX/r3b.tsv")"
# the default list is two lines too
( base_env; unset HYG_MODEL_CACHES; hyg plan > "$FX/r3c.tsv" 2>/dev/null )
plan_row model-caches remove "$HOME/.cache/whisper" "$FX/r3c.tsv" && plan_row model-caches remove "$HOME/.cache/codex-runtimes" "$FX/r3c.tsv" \
  && ok "R3 the default list plans both default caches" || bad "R3 the default list: $(cat "$FX/r3c.tsv")"
# a legacy one-line, space-separated value is one (missing) path and is warned about
( base_env; export HYG_MODEL_CACHES="$HOME/.cache/whisper $HOME/.cache/codex-runtimes"; hyg plan > "$FX/r3d.tsv" 2>"$FX/r3d.err" ); rc=$?
[ "$rc" = 0 ] && [ ! -s "$FX/r3d.tsv" ] && grep -q 'one path per line' "$FX/r3d.err" \
  && ok "R3 a legacy space-separated value plans nothing and warns" || bad "R3 legacy value: rc=$rc $(cat "$FX/r3d.tsv" "$FX/r3d.err")"
( base_env; export HYG_WT_NESTED="wt _worktrees"; hyg plan > /dev/null 2>"$FX/r3e.err" ); rc=$?
[ "$rc" = 0 ] && grep -q 'one name per line' "$FX/r3e.err" && ok "R3 a legacy one-line HYG_WT_NESTED warns" || bad "R3 legacy HYG_WT_NESTED: rc=$rc $(cat "$FX/r3e.err")"
expect_refused "R3 HYG_WT_NESTED entry with a /" HYG_WT_NESTED="wt/x"
expect_refused "R3 HYG_WT_NESTED entry with a *" HYG_WT_NESTED="*"

# ---- R4: a symlinked component in a model-cache path -------------------------------------------------
OUT4="$FX/outside4"; mkdir -p "$OUT4/models/whisper"; echo precious > "$OUT4/models/whisper/data.bin"
touch -t "$OLD" "$OUT4/models/whisper"
ln -s "$OUT4/models" "$HOME/.cache/models-link"
M4="$HOME/.cache/models-link/whisper"
( base_env; export HYG_MODEL_CACHES="$M4"; hyg plan > "$FX/r4.tsv" 2>/dev/null )
awk -F'\t' -v p="$M4" '$5==p && $2=="remove" {f=1} END{exit f}' "$FX/r4.tsv" && ok "R4 plan never marks the symlinked model path remove" \
  || bad "R4 plan marks the symlinked model path remove"
plan_row model-caches keep "$M4" "$FX/r4.tsv" && grep -q 'symlink-in-path' "$FX/r4.tsv" && ok "R4 kept with reason symlink-in-path" \
  || bad "R4 not kept as symlink-in-path: $(cat "$FX/r4.tsv")"
printf 'model-caches\t%s\n' "$M4" > "$FX/r4-plan.tsv"
( base_env; export HYG_MODEL_CACHES="$M4"; hyg apply "$FX/r4-plan.tsv" > "$FX/r4-apply.tsv" 2>/dev/null )
awk -F'\t' '$2=="refused"' "$FX/r4-apply.tsv" | grep -q . && [ -f "$OUT4/models/whisper/data.bin" ] \
  && ok "R4 apply of a hand-written line refuses it and the outside data survives" || bad "R4 apply: $(cat "$FX/r4-apply.tsv")"
# the cache entry itself being a symlink
ln -s "$OUT4/models/whisper" "$HOME/.cache/whisper-link"
( base_env; export HYG_MODEL_CACHES="$HOME/.cache/whisper-link"; hyg run > /dev/null 2>&1 )
[ -f "$OUT4/models/whisper/data.bin" ] && [ -L "$HOME/.cache/whisper-link" ] && ok "R4 a model-cache entry that is itself a symlink is kept" \
  || bad "R4 a symlinked model-cache entry was followed or removed"
( base_env; export HYG_MODEL_CACHES="$M4"; hyg run > /dev/null 2>&1 )
[ -f "$OUT4/models/whisper/data.bin" ] && ok "R4 run leaves the outside data" || bad "R4 run removed data outside \$HOME"

# ---- R5: DEFAULT config, a symlinked component inside a browser profile -----------------------------
OUT5="$FX/outside5"; mkdir -p "$OUT5/Default/Cache"; echo precious > "$OUT5/Default/Cache/data_0"
P5="$HOME/.cache/playwright-X"; mkdir -p "$P5"; ln -s "$OUT5/Default" "$P5/Default"
# known-positive profile next to it, no symlink
PG="$HOME/.cache/playwright-good"; mkdir -p "$PG/Default/Cache"; echo c > "$PG/Default/Cache/data_0"
# whole profile is a symlink to the outside
OUT5B="$FX/outside5b"; mkdir -p "$OUT5B/Default/Cache"; echo precious > "$OUT5B/Default/Cache/data_0"
ln -s "$OUT5B" "$HOME/.cache/playwright-linked"
# DEFAULT config: no HYG_* at all except the log and the inert gh/git (no worktree root exists anyway)
( unset HYG_DERIVED_DATA HYG_PLUGIN_CACHE HYG_PW_GLOB HYG_MODEL_CACHES HYG_WT_ROOT HYG_WT_GLOB HYG_WT_NESTED HYG_WT_DEPTH
  export HYG_LOG="$FX/hygiene.log" HYG_WT_MERGED_PR_CHECK=0 HYG_GH=/usr/bin/false
  mv "$HOME/.cache/whisper" "$FX/whisper-aside"; mv "$HOME/.cache/codex-runtimes" "$FX/codex-aside"
  hyg plan > "$FX/r5.tsv" 2>"$FX/r5.err"
  printf 'browser-caches\t%s\nbrowser-caches\t%s\n' "$P5/Default/Cache" "$HOME/.cache/playwright-linked/Default/Cache" > "$FX/r5-plan.tsv"
  hyg apply "$FX/r5-plan.tsv" > "$FX/r5-apply.tsv" 2>/dev/null
  hyg run > /dev/null 2>&1 )
awk -F'\t' -v a="$P5/" -v b="$HOME/.cache/playwright-linked/" '(index($5,a)==1 || index($5,b)==1) && $2=="remove" {f=1} END{exit f}' "$FX/r5.tsv" \
  && ok "R5 default config: nothing behind a symlinked profile component is planned remove" || bad "R5 plan: $(cat "$FX/r5.tsv")"
[ "$(awk -F'\t' '$2=="refused"' "$FX/r5-apply.tsv" | wc -l | tr -d ' ')" = 2 ] && ok "R5 apply refuses both hand-written lines" \
  || bad "R5 apply did not refuse both: $(cat "$FX/r5-apply.tsv")"
[ -f "$OUT5/Default/Cache/data_0" ] && [ -f "$OUT5B/Default/Cache/data_0" ] && ok "R5 outside data survives plan, apply and run" \
  || bad "R5 data outside \$HOME was removed"
plan_row browser-caches remove "$PG/Default/Cache" "$FX/r5.tsv" && ok "R5 known-positive: the real profile's cache is planned remove" \
  || bad "R5 known-positive: the real profile's cache is not planned: $(cat "$FX/r5.tsv" "$FX/r5.err")"
[ ! -e "$PG/Default/Cache" ] && ok "R5 known-positive: run removed the real profile's cache" || bad "R5 known-positive: real cache still there"

# ---- R6: HYG_WT_ROOT equal to $HOME --------------------------------------------------------------------
q(){ "$GITBIN" "$@" >/dev/null 2>&1 || { echo "setup failed: git $*"; exit 1; }; }
ORIGIN="$FX/origin.git"; q init -q --bare "$ORIGIN"
MAIN="$HOME/code/demo"; mkdir -p "$HOME/code"; q clone -q "$ORIGIN" "$MAIN"
echo a > "$MAIN/a"; q -C "$MAIN" add a; q -C "$MAIN" commit -qm init; q -C "$MAIN" push -q origin HEAD:refs/heads/main
WT6="$HOME/agent-wt-1"; q -C "$MAIN" worktree add -q -b w6 "$WT6"; q -C "$WT6" push -q origin w6
WTC="$HOME/code/agent-wt-2"; q -C "$MAIN" worktree add -q -b w7 "$WTC"; q -C "$WTC" push -q origin w7
find "$WT6" "$WTC" -exec touch -h -t "$OLD" {} + 2>/dev/null
expect_refused "R6 HYG_WT_ROOT=\$HOME"  HYG_WT_ROOT="$HOME"
expect_refused "R6 HYG_WT_ROOT=\$HOME/" HYG_WT_ROOT="$HOME/"
[ -d "$WT6" ] && ok "R6 the worktree directly in \$HOME survives" || bad "R6 the worktree directly in \$HOME was removed"
( base_env; export HYG_WT_ROOT="$HOME/code" HYG_WT_AGE_DAYS=1; hyg plan > "$FX/r6.tsv" 2>/dev/null )
plan_row worktrees remove "$WTC" "$FX/r6.tsv" && ok "R6 known-positive: the same kind of worktree under ~/code is planned remove" \
  || bad "R6 known-positive: $(cat "$FX/r6.tsv")"

# ---- apply gate: non-canonical lines ------------------------------------------------------------------
mkdir -p "$HOME/mc-ok"; touch -t "$OLD" "$HOME/mc-ok"
printf 'model-caches\t%s\nmodel-caches\t%s\n' "$HOME//mc-ok" "$HOME/mc-ok/" > "$FX/nc.tsv"
( base_env; export HYG_MODEL_CACHES="$HOME/mc-ok"; hyg apply "$FX/nc.tsv" > "$FX/nc-apply.tsv" 2>/dev/null )
[ "$(awk -F'\t' '$2=="refused"' "$FX/nc-apply.tsv" | wc -l | tr -d ' ')" = 2 ] && [ -d "$HOME/mc-ok" ] \
  && ok "apply refuses non-canonical spellings of a listed path" || bad "non-canonical apply: $(cat "$FX/nc-apply.tsv")"
printf 'model-caches\t%s\n' "$HOME" > "$FX/home.tsv"
( base_env; hyg apply "$FX/home.tsv" > "$FX/home-apply.tsv" 2>/dev/null )
awk -F'\t' '$2=="refused"' "$FX/home-apply.tsv" | grep -q . && home_intact && ok "apply refuses \$HOME itself" || bad "apply of \$HOME: $(cat "$FX/home-apply.tsv")"

home_intact && ok "final: home data intact" || bad "final: home data missing"
echo "---"; echo "runner: $(uname -s), $(/bin/bash --version | head -1)"; echo "pass=$NOK fail=$FAILN"
[ "$FAILN" = 0 ]
