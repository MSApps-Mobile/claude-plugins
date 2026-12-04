#!/bin/bash
# hygiene-inuse-fail-closed.test.sh — card KYpfPmiy: inuse() must never read a failed or blind lsof as
# "nobody is using this", and must read a healthy lsof's rows rather than its exit code.
#
# Both categories that call inuse() are exercised, browser-caches (inuse on the profile) and model-caches
# (inuse on the cache dir), each on a POPULATED fixture (an empty one hid the bug: there `lsof +D` exits 0).
#
#   KNOWN-POSITIVE  real lsof, nobody inside            → plan lists the item as remove
#   KNOWN-NEGATIVE  real lsof, a process holds a file    → keep, reason profile-in-use / in-use
#                   (on macOS `lsof +D` exits 1 here although it printed the rows: the old inuse() removed it)
#   KNOWN-NEGATIVE  stub lsof exit 0, no output          → keep, reason *lsof-blind
#   KNOWN-NEGATIVE  stub lsof exit 1, no output          → keep, reason *lsof-blind
#   KNOWN-NEGATIVE  real lsof rows but exit 2 (an error) → keep, reason *lsof-blind (the read may be partial)
#   KNOWN-NEGATIVE  lsof binary missing                  → keep, reason *lsof-unavailable
#   KNOWN-NEGATIVE  apply re-checks with a blind lsof    → refused, nothing deleted
#   STRUCTURE       inuse() reads main's $HYG_LSOF (one lsof path, /usr/bin/lsof fallback); no second LSOF var
#
# The test can fail: HYG_UNDER_TEST=<path to an older hygiene.sh> runs the same cases against it; the
# pre-fix script fails the in-use and every stub case. macOS only (hygiene.sh calls /usr/sbin/lsof,
# /usr/bin/du by absolute path); elsewhere it prints SKIP and exits 0. Nothing touches the real HOME.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="${HYG_UNDER_TEST:-$HERE/../scripts/hygiene.sh}"
[ "$(uname -s)" = Darwin ] || { echo "SKIP: hygiene.sh is macOS-only (uname=$(uname -s))"; exit 0; }
[ -f "$HYG" ] || { echo "FAIL: $HYG not found"; exit 1; }
[ -x /usr/sbin/lsof ] || { echo "FAIL: /usr/sbin/lsof missing on a Darwin runner"; exit 1; }

FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-inuse.XXXXXX")" || exit 1
FX="$(cd "$FX" && pwd -P)"   # lsof reports resolved paths (/private/var/...), so the fixture must be resolved too
HOLDER=""
cleanup(){ [ -n "$HOLDER" ] && { kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null; }; rm -rf "$FX"; }
trap cleanup EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config"
mkdir -p "$HOME"
export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
export HYG_PW_GLOB="$HOME/.cache/playwright-*" HYG_WT_ROOT="$HOME/wt-none"
export HYG_WT_MERGED_PR_CHECK=0 HYG_GH=/usr/bin/false
MC="$HOME/.cache/whisper"; export HYG_MODEL_CACHES="$MC" HYG_MODEL_CACHE_AGE_DAYS=7
PROF="$HOME/.cache/playwright-test"; CACHE="$PROF/Default/Cache"

NOK=0; FAILN=0
ok(){ NOK=$((NOK+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }

fixture(){  # a populated profile and a populated, week-old model cache
  rm -rf "$HOME/.cache"
  mkdir -p "$CACHE" "$PROF/Default/Local Storage" "$MC/models"
  echo cache > "$CACHE/data_0"; echo ls > "$PROF/Default/Local Storage/leveldb_0"; echo cookies > "$PROF/Default/Cookies"
  echo weights > "$MC/models/base.pt"
  /usr/bin/touch -t 202001010000 "$MC"
}
STUBS="$FX/stubs"; mkdir -p "$STUBS"
printf '#!/bin/sh\nexit 0\n' > "$STUBS/lsof-exit0"; printf '#!/bin/sh\nexit 1\n' > "$STUBS/lsof-exit1"
printf '#!/bin/sh\n/usr/sbin/lsof "$@"\nexit 2\n' > "$STUBS/lsof-exit2"   # real rows (canary seen), then an error exit
chmod +x "$STUBS/lsof-exit0" "$STUBS/lsof-exit1" "$STUBS/lsof-exit2"

row(){  # plan-file category path → "action<TAB>reason" or empty
  /usr/bin/awk -F'\t' -v c="$2" -v p="$3" '$1==c && $5==p {print $2"\t"$4; exit}' "$1"; }
expect(){  # label plan-file category path action reason
  local got; got="$(row "$2" "$3" "$4")"
  if [ "$got" = "$5"$'\t'"$6" ]; then ok "$1: $3 $5 ($6)"; else bad "$1: $3 expected '$5 $6', got '${got:-<no row>}'"; fi; }
plan_with(){  # lsof-path-or-empty → plan on stdout
  if [ -n "$1" ]; then HYG_LSOF="$1" bash "$HYG" plan 2>>"$FX/plan.err"; else bash "$HYG" plan 2>>"$FX/plan.err"; fi; }

# --- KNOWN-POSITIVE: real lsof, idle fixture → both are removable ---------------------------------
fixture; P="$FX/plan-idle.tsv"; plan_with "" > "$P"
expect "real lsof, idle" "$P" browser-caches "$CACHE" remove regenerable-browser-cache
expect "real lsof, idle" "$P" model-caches "$MC" remove re-downloadable-model-cache

# --- KNOWN-NEGATIVE: real lsof, a process holds a file inside → kept -------------------------------
for target in "$CACHE/data_0" "$MC/models/base.pt"; do
  fixture
  ( exec 9<"$target"; exec /bin/sleep 60 ) </dev/null >/dev/null 2>&1 & HOLDER=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do /usr/sbin/lsof -a -p "$HOLDER" -d 9 >/dev/null 2>&1 && break; /bin/sleep 0.1; done
  P="$FX/plan-held.tsv"; plan_with "" > "$P"
  case "$target" in
    "$CACHE"/*) expect "real lsof, file held in profile" "$P" browser-caches "$CACHE" keep profile-in-use;;
    *)          expect "real lsof, file held in model cache" "$P" model-caches "$MC" keep in-use;;
  esac
  kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null; HOLDER=""
done

# --- KNOWN-NEGATIVE: failed or blind lsof → kept, reason recorded ---------------------------------
for c in "exit0:$STUBS/lsof-exit0:lsof-blind" "exit1:$STUBS/lsof-exit1:lsof-blind" "exit2:$STUBS/lsof-exit2:lsof-blind" "missing:$FX/no-such-lsof:lsof-unavailable"; do
  name="${c%%:*}"; rest="${c#*:}"; bin="${rest%%:*}"; why="${rest#*:}"
  fixture; P="$FX/plan-$name.tsv"; plan_with "$bin" > "$P"
  expect "stub lsof $name" "$P" browser-caches "$CACHE" keep "profile-$why"
  expect "stub lsof $name" "$P" model-caches "$MC" keep "$why"
done

# --- KNOWN-NEGATIVE: apply re-checks; a blind lsof at apply time refuses the planned removals -------
fixture; P="$FX/plan-idle2.tsv"; plan_with "" > "$P"
/usr/bin/awk -F'\t' '$2=="remove"{print $1"\t"$5}' "$P" > "$FX/apply.tsv"
if [ "$(/usr/bin/wc -l < "$FX/apply.tsv" | tr -d ' ')" = 2 ]; then ok "idle plan has 2 removals to re-check"; else bad "idle plan removal count: $(cat "$FX/apply.tsv")"; fi
HYG_LSOF="$STUBS/lsof-exit1" bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>>"$FX/plan.err"
if [ -f "$CACHE/data_0" ] && [ -f "$MC/models/base.pt" ]; then ok "apply with a blind lsof deleted nothing"
else bad "apply with a blind lsof deleted a cache"; fi
if /usr/bin/awk -F'\t' '$2=="refused" && $4 ~ /lsof-blind$/ {n++} END{exit !(n==2)}' "$FX/apply.out"; then ok "apply refused both with an lsof-blind reason"
else bad "apply rows: $(cat "$FX/apply.out")"; fi

# --- STRUCTURE: one lsof path (review 6188470499) -----------------------------------------------------
if /usr/bin/grep -Eq '^[[:space:]]*(local[[:space:]]+)?LSOF=' "$HYG"; then bad "hygiene.sh defines a second LSOF variable"
else ok "no second LSOF variable"; fi
body="$(/usr/bin/awk '/^inuse\(\)\{/{f=1} f{print} f && /INUSE_WHY=not-in-use; return 1; \}/{exit}' "$HYG")"
if printf '%s\n' "$body" | /usr/bin/grep -q '"\$HYG_LSOF" +D' && ! printf '%s\n' "$body" | /usr/bin/grep -q '\$LSOF'; then
  ok "inuse() runs \$HYG_LSOF"; else bad "inuse() does not read \$HYG_LSOF"; fi

# --- no canary left behind -------------------------------------------------------------------------
if /usr/sbin/lsof +D "$HOME" -F p 2>/dev/null | /usr/bin/grep -q '^p'; then bad "a process is still inside the fixture after the runs"
else ok "no process left inside the fixture"; fi

echo "# $NOK ok, $FAILN failed"
[ "$FAILN" = 0 ]
