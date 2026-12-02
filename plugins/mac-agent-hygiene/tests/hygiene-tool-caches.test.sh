#!/bin/bash
# hygiene-tool-caches.test.sh — card FizQP9rq: the tool-caches category and the LOW-disk behaviour,
# against the REAL scripts/hygiene.sh with stub `uv` / `npm` binaries (no real cache is touched).
#
#   KNOWN-POSITIVE  OK disk  : plan lists ~/.cache/uv and ~/.npm as remove / prune-unused…; apply runs
#                              `uv cache prune` and `npm cache verify`, never `clean`
#   KNOWN-POSITIVE  LOW disk : (HYG_LOW_GB huge) plan says low-disk-full-clean; apply runs `uv cache clean`
#                              and `npm cache clean --force`; the freed size is before-after
#   KNOWN-NEGATIVE  a tool that is not installed keeps its cache (uv-not-found); nothing is removed
#   KNOWN-NEGATIVE  apply REFUSES a hand-written tool-caches line for any other path
#   KNOWN-NEGATIVE  the cache directory itself is never rm -rf'd by hygiene (the stub decides what goes)
#   KNOWN-POSITIVE  a kept worktree carries its reason in the plan row; LOW shortens the idle window
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="$HERE/../scripts/hygiene.sh"
[ "$(uname -s)" = Darwin ] || { echo "SKIP: hygiene.sh is macOS-only (uname=$(uname -s))"; exit 0; }
[ -f "$HYG" ] || { echo "FAIL: $HYG not found"; exit 1; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-tc-test.XXXXXX")" || exit 1
trap 'rm -rf "$FX"' EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config"
mkdir -p "$HOME" "$FX/bin"
export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
export HYG_PW_GLOB="$HOME/pw-none-*" HYG_MODEL_CACHES="$HOME/mc-none" HYG_WT_ROOT="$HOME/wt-none"
export HYG_WT_MERGED_PR_CHECK=0 HYG_GH=/usr/bin/false
export HYG_UV_CACHE="$HOME/.cache/uv" HYG_NPM_CACHE="$HOME/.npm"
NOK=0; FAILN=0
ok(){ NOK=$((NOK+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }

CALLS="$FX/calls"
# The stubs record their argv and, on a prune/clean, delete part / all of the cache like the real tools.
cat > "$FX/bin/uv" <<STUB
#!/bin/bash
echo "uv \$*" >> "$CALLS"
case "\$*" in "cache clean") rm -rf "\$UV_CACHE_DIR"/*;; "cache prune") rm -f "\$UV_CACHE_DIR"/stale;; esac
STUB
cat > "$FX/bin/npm" <<STUB
#!/bin/bash
echo "npm \$*" >> "$CALLS"
case "\$*" in "cache clean --force --cache "*) rm -rf "\$5"/*;; esac
STUB
chmod +x "$FX/bin/uv" "$FX/bin/npm"
export HYG_UV="$FX/bin/uv" HYG_NPM="$FX/bin/npm"

fill(){ rm -rf "$HYG_UV_CACHE" "$HYG_NPM_CACHE"; mkdir -p "$HYG_UV_CACHE" "$HYG_NPM_CACHE"
  dd if=/dev/zero of="$HYG_UV_CACHE/stale" bs=1024 count=2048 2>/dev/null
  dd if=/dev/zero of="$HYG_UV_CACHE/live" bs=1024 count=1024 2>/dev/null
  dd if=/dev/zero of="$HYG_NPM_CACHE/blob" bs=1024 count=512 2>/dev/null; : > "$CALLS"; }

# ---- OK disk: prune / verify --------------------------------------------------------------------
fill
PLAN="$FX/plan.tsv"; HYG_LOW_GB=0 /bin/bash "$HYG" plan > "$PLAN"
awk -F'\t' '$1=="tool-caches"&&$2=="remove"&&$4 ~ /^prune-unused/' "$PLAN" | grep -q "$HYG_UV_CACHE" && ok "OK disk: uv cache planned as prune" || bad "OK disk: uv cache planned as prune"
awk -F'\t' '$1=="tool-caches"&&$2=="remove"&&$4 ~ /^prune-unused/' "$PLAN" | grep -q "$HYG_NPM_CACHE" && ok "OK disk: npm cache planned as verify" || bad "OK disk: npm cache planned as verify"
awk -F'\t' '$2=="remove"{print $1"\t"$5}' "$PLAN" > "$FX/apply.tsv"
HYG_LOW_GB=0 /bin/bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
grep -qx "uv cache prune" "$CALLS" && ok "OK disk: ran uv cache prune" || bad "OK disk: ran uv cache prune"
grep -qx "npm cache verify --cache $HYG_NPM_CACHE" "$CALLS" && ok "OK disk: ran npm cache verify" || bad "OK disk: ran npm cache verify"
grep -q "clean" "$CALLS" && bad "OK disk: no clean was run" || ok "OK disk: no clean was run"
[ -f "$HYG_UV_CACHE/live" ] && [ ! -e "$HYG_UV_CACHE/stale" ] && ok "OK disk: prune dropped only the stale entry" || bad "OK disk: prune dropped only the stale entry"
awk -F'\t' '$1=="tool-caches"&&$2=="removed"&&$3==2048' "$FX/apply.out" | grep -q . && ok "OK disk: freed = before - after (2048 KB)" || { bad "OK disk: freed = before - after"; cat "$FX/apply.out"; }

# ---- LOW disk: full clean -----------------------------------------------------------------------
fill
HYG_LOW_GB=999999 /bin/bash "$HYG" plan > "$PLAN"
awk -F'\t' '$1=="tool-caches"&&$2=="remove"&&$4=="low-disk-full-clean"' "$PLAN" | wc -l | grep -qx ' *2' && ok "LOW: both caches planned as low-disk-full-clean" || bad "LOW: both caches planned as low-disk-full-clean"
awk -F'\t' '$2=="remove"{print $1"\t"$5}' "$PLAN" > "$FX/apply.tsv"
HYG_LOW_GB=999999 /bin/bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
grep -qx "uv cache clean" "$CALLS" && ok "LOW: ran uv cache clean" || bad "LOW: ran uv cache clean"
grep -qx "npm cache clean --force --cache $HYG_NPM_CACHE" "$CALLS" && ok "LOW: ran npm cache clean --force" || bad "LOW: ran npm cache clean --force"
[ -d "$HYG_UV_CACHE" ] && [ -z "$(ls -A "$HYG_UV_CACHE")" ] && ok "LOW: cache emptied by the tool, directory itself kept" || bad "LOW: cache emptied by the tool"
awk -F'\t' '$1=="tool-caches"&&$2=="removed"&&$3==3072' "$FX/apply.out" | grep -q . && ok "LOW: freed 3072 KB reported for uv" || { bad "LOW: freed reported"; cat "$FX/apply.out"; }

# ---- negatives ----------------------------------------------------------------------------------
fill
HYG_UV=/nonexistent/uv HYG_LOW_GB=999999 /bin/bash "$HYG" plan > "$PLAN"
awk -F'\t' '$1=="tool-caches"&&$2=="keep"&&$4=="uv-not-found"' "$PLAN" | grep -q "$HYG_UV_CACHE" && ok "missing uv: cache kept (uv-not-found)" || bad "missing uv: cache kept (uv-not-found)"
mkdir -p "$HOME/Documents"; echo precious > "$HOME/Documents/x"
printf 'tool-caches\t%s\ntool-caches\t%s\n' "$HOME/Documents" "$HYG_UV_CACHE/live" > "$FX/hand.tsv"
/bin/bash "$HYG" apply "$FX/hand.tsv" > "$FX/hand.out" 2>&1
[ -f "$HOME/Documents/x" ] && [ -f "$HYG_UV_CACHE/live" ] && ok "apply refuses hand-written tool-caches paths" || bad "apply refuses hand-written tool-caches paths"
awk -F'\t' '$2=="refused"' "$FX/hand.out" | wc -l | tr -d ' '  | grep -qx 2 && ok "both hand-written lines reported refused" || bad "both hand-written lines reported refused"

# ---- keep reasons + LOW idle window -------------------------------------------------------------
G=$(command -v git) || { echo "SKIP worktree part: no git"; echo "tool-caches: $NOK ok, $FAILN failed"; [ $FAILN = 0 ]; exit; }
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
ORIGIN="$FX/o.git"; "$G" init -q --bare "$ORIGIN"; MAIN="$HOME/code/demo"; "$G" clone -q "$ORIGIN" "$MAIN" 2>/dev/null
echo a > "$MAIN/a"; "$G" -C "$MAIN" add a; "$G" -C "$MAIN" commit -qm init; "$G" -C "$MAIN" push -q origin HEAD:main 2>/dev/null
WT="$HOME/code/agent-wt-1"; "$G" -C "$MAIN" worktree add -q -b feat "$WT"; echo b > "$WT/b"; "$G" -C "$WT" add b; "$G" -C "$WT" commit -qm w; "$G" -C "$WT" push -q origin feat 2>/dev/null
find "$WT" -not -path '*/.git*' -exec touch -t "$(date -v-4d +%Y%m%d%H%M)" {} + 2>/dev/null; touch -t "$(date -v-4d +%Y%m%d%H%M)" "$WT"
export HYG_WT_ROOT="$HOME/code" HYG_GIT="$G" HYG_WT_AGE_DAYS=7
HYG_LOW_GB=0 /bin/bash "$HYG" plan | awk -F'\t' '$1=="worktrees"' > "$FX/wt.out"
awk -F'\t' '$2=="keep"&&$4=="touched-recently"' "$FX/wt.out" | grep -q agent-wt-1 && ok "OK disk: 4-day-old worktree kept with reason touched-recently" || { bad "OK disk: kept with reason"; cat "$FX/wt.out"; }
grep -q 'keeps: touched-recently=1' "$HYG_LOG" && ok "plan log names keep reasons with counts" || bad "plan log names keep reasons with counts"
HYG_LOW_GB=999999 /bin/bash "$HYG" plan | awk -F'\t' '$1=="worktrees"' > "$FX/wt.out"
awk -F'\t' '$2=="remove"&&$4=="pushed"' "$FX/wt.out" | grep -q agent-wt-1 && ok "LOW: the same pushed worktree is removable (2-day window)" || { bad "LOW: removable"; cat "$FX/wt.out"; }
echo "tool-caches: $NOK ok, $FAILN failed"; [ $FAILN = 0 ]
