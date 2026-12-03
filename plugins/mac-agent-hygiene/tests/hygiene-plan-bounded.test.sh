#!/bin/bash
# hygiene-plan-bounded.test.sh — card bWg1k9ka: `hygiene.sh plan` and the hygiene_plan MCP tool finish in
# bounded time at ~1,200 worktrees, however slow one worktree's probes are.
#
# Measured 2026-11-10: hygiene_plan over 1,220 worktrees under ~/code/wt sent no response for 1,803 s.
# Here: 1,200 linked-worktree fixtures (a stub git answers every verb; the `slow-*` ones hang in
# `git status`), run against the REAL scripts/hygiene.sh and server/index.js.
#
#   KNOWN-POSITIVE  a plan over 1,200 dirs with 6 hanging probes finishes inside TIME_CAP_S and lists all 1,200
#   KNOWN-POSITIVE  each hanging worktree reads keep/probe-timeout (killed at HYG_PROBE_TIMEOUT_S, not removed)
#   KNOWN-POSITIVE  the other 1,194 read remove/pushed
#   KNOWN-POSITIVE  progress lines `progress<TAB>worktrees<TAB>n<TAB>1200` stream on stderr, the last one 1200/1200
#   KNOWN-NEGATIVE  HYG_PLAN_BUDGET_S=1: probing stops, the rest read keep/plan-budget-exceeded, none remove
#   KNOWN-POSITIVE  HYG_PLAN_START=7 rotates the worktree list (same rows, different first row)
#   KNOWN-POSITIVE  HYG_CATEGORIES limits the probe to the named categories
#   MCP             hygiene_plan pages its items (limit/offset/next_offset), counts cover the whole plan,
#                   sends notifications/progress for a progressToken, and ping answers while a plan runs
# Nothing touches the real HOME: HOME is a fixture dir.
# shellcheck disable=SC2015
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="$HERE/../scripts/hygiene.sh"; SRV="$HERE/../server/index.js"
for b in /usr/bin/find /usr/bin/du /usr/bin/sort /usr/bin/awk /bin/df /usr/bin/perl /usr/bin/mktemp; do
  [ -x "$b" ] || { echo "SKIP: $b not found"; exit 0; }
done
NODE="$(command -v node)" || NODE=""
N=1200; SLOW="slow-1 slow-2 slow-3 slow-4 slow-5 slow-6"; TIME_CAP_S=${TIME_CAP_S:-600}; NS=60   # NS: the small tree the budget / rotation / MCP checks use

FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-bounded-test.XXXXXX")" || exit 1
FX="$(cd "$FX" && pwd -P)"
trap 'rm -rf "$FX"' EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config"; mkdir -p "$HOME"
WT="$HOME/code/wt"; GD="$FX/gitdirs"; mkdir -p "$WT" "$GD/common"

# --- fixtures: $N dirs with a `.git` pointer file, all idle (mtime 2020) -----------------------------------
i=1; : > "$FX/names"
while [ $i -le $N ]; do
  if [ $i -le 6 ]; then n="slow-$i"; else n="pipe-$(printf '%04d' $i)"; fi
  echo "$n" >> "$FX/names"; i=$((i+1))
done
while read -r n; do mkdir -p "$WT/$n" "$GD/$n"; echo "gitdir: $GD/$n" > "$WT/$n/.git"; echo x > "$WT/$n/f"; done < "$FX/names"
# a small second root (first $NS names, incl. slow-1..6) so the budget, rotation and MCP checks do not each re-walk 1,200
SMALL="$HOME/small"; mkdir -p "$SMALL/wt"; head -$NS "$FX/names" | while read -r n; do cp -R "$WT/$n" "$SMALL/wt/$n"; done
find "$WT" "$SMALL" -exec touch -t 202001010000 {} + 2>/dev/null

# stub git: a clean, pushed linked worktree; `slow-*` hangs in status (a stuck fsmonitor / network mount)
cat > "$FX/git" <<STUB
#!/bin/bash
d="\$2"; shift 2
case "\$1" in
  rev-parse) case "\$*" in *--git-common-dir*) echo "$GD/common";; *--git-dir*) echo "$GD/\$(basename "\$d")";;
                           *--abbrev-ref*) echo main;; *) echo deadbeef;; esac;;
  status) case "\$(basename "\$d")" in slow-*) sleep 120;; esac;;
  branch) echo "  origin/main";;
  *) exit 1;;
esac
STUB
chmod +x "$FX/git"

export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
export HYG_PW_GLOB="$HOME/pw-none-*" HYG_MODEL_CACHES="$HOME/mc-none" HYG_SCAFFOLD_ARCHIVE="$FX/archive"
export HYG_WT_AGE_DAYS=1 HYG_WT_MERGED_PR_CHECK=0 HYG_GIT="$FX/git" HYG_GH="" HYG_WT_DEPTH=2
unset HYG_WT_ROOT HYG_WT_GLOB HYG_WT_NESTED; export HYG_WT_ROOT="$HOME/code"

NOK=0; FAILN=0
ok(){ NOK=$((NOK+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }
col(){ awk -F'\t' -v c="$1" -v v="$2" '$c==v' ; }

# ---- 1. full plan, six hanging probes ---------------------------------------------------------------------
T0=$SECONDS
HYG_PROBE_TIMEOUT_S=2 bash "$HYG" plan > "$FX/plan.tsv" 2> "$FX/plan.err"; RC=$?
ELAPSED=$((SECONDS-T0))
[ $RC = 0 ] && ok "plan exits 0" || bad "plan exit $RC"
[ "$ELAPSED" -le "$TIME_CAP_S" ] && ok "1,200-worktree plan with 6 hanging probes finished in ${ELAPSED}s (cap ${TIME_CAP_S}s)" || bad "plan took ${ELAPSED}s, cap ${TIME_CAP_S}s"
[ "$(wc -l < "$FX/plan.tsv" | tr -d ' ')" = "$N" ] && ok "all $N worktrees are listed" || bad "rows: $(wc -l < "$FX/plan.tsv")"
[ "$(col 4 probe-timeout < "$FX/plan.tsv" | col 2 keep | wc -l | tr -d ' ')" = 6 ] && ok "the 6 hanging worktrees read keep/probe-timeout" || bad "probe-timeout rows: $(col 4 probe-timeout < "$FX/plan.tsv" | wc -l)"
[ "$(col 4 pushed < "$FX/plan.tsv" | col 2 remove | wc -l | tr -d ' ')" = $((N-6)) ] && ok "the other $((N-6)) read remove/pushed" || bad "remove/pushed rows: $(col 4 pushed < "$FX/plan.tsv" | wc -l)"
grep -q 'slow-1$' "$FX/plan.tsv" && col 5 "$WT/slow-1" < "$FX/plan.tsv" | grep -q "keep" && ok "slow-1 is a keep row" || bad "slow-1 not kept"
[ "$(col 1 progress < "$FX/plan.err" | wc -l | tr -d ' ')" -ge 40 ] && ok "progress streams on stderr (one line per 25)" || bad "progress lines: $(grep -c '^progress' "$FX/plan.err")"
tail -1 "$FX/plan.err" | grep -q "^progress	worktrees	$N	$N$" && ok "last progress line is $N/$N" || bad "last progress: $(tail -1 "$FX/plan.err")"
grep -q 'progress: worktrees' "$HYG_LOG" && ok "progress is in the log too" || bad "no progress in log"

# ---- 2. wall-clock budget -----------------------------------------------------------------------------------
HYG_WT_ROOT="$SMALL" HYG_PROBE_TIMEOUT_S=2 HYG_PLAN_BUDGET_S=1 bash "$HYG" plan > "$FX/budget.tsv" 2>/dev/null
NB=$(col 4 plan-budget-exceeded < "$FX/budget.tsv" | wc -l | tr -d ' ')
[ "$NB" -gt 0 ] && [ "$(wc -l < "$FX/budget.tsv" | tr -d ' ')" = "$NS" ] && ok "budget 1s: $NB rows deferred, all $NS still listed" || bad "budget rows deferred=$NB"
[ "$(col 4 plan-budget-exceeded < "$FX/budget.tsv" | col 2 remove | wc -l | tr -d ' ')" = 0 ] && ok "a deferred row is never remove" || bad "a deferred row was remove"

# ---- 3. rotation + category filter ----------------------------------------------------------------------------
HYG_WT_ROOT="$SMALL" HYG_PROBE_TIMEOUT_S=2 HYG_PLAN_START=7 HYG_CATEGORIES=worktrees HYG_PLAN_BUDGET_S=0 bash "$HYG" plan > "$FX/rot.tsv" 2>/dev/null
[ "$(wc -l < "$FX/rot.tsv" | tr -d ' ')" = "$NS" ] && [ "$(sed -n 1p "$FX/rot.tsv" | cut -f5)" != "$(sed -n 1p "$FX/budget.tsv" | cut -f5)" ] && ok "HYG_PLAN_START=7 starts the list elsewhere" || bad "rotation did not move the first row"
mkdir -p "$HOME/dd-one/AppA"
HYG_DERIVED_DATA="$HOME/dd-one" HYG_CATEGORIES=derived-data bash "$HYG" plan 2>/dev/null > "$FX/cat.tsv"
[ "$(wc -l < "$FX/cat.tsv" | tr -d ' ')" = 1 ] && grep -q '^derived-data' "$FX/cat.tsv" && ok "HYG_CATEGORIES=derived-data probes only derived-data" || bad "category filter rows: $(wc -l < "$FX/cat.tsv")"

# ---- 4. MCP server: paging, progress, ping while planning ---------------------------------------------------
if [ -z "$NODE" ]; then echo "SKIP: node not found (MCP checks)"; else
  {
    echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}'
    echo '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"hygiene_plan","arguments":{"categories":["worktrees"],"limit":50},"_meta":{"progressToken":"p1"}}}'
    echo '{"jsonrpc":"2.0","id":3,"method":"ping"}'
    echo '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"hygiene_plan","arguments":{"categories":["worktrees"],"limit":50,"offset":10}}}'
    echo '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"hygiene_plan","arguments":{"limit":0}}}'
  } > "$FX/mcp.in"
  HYG_WT_ROOT="$SMALL" HYG_PROBE_TIMEOUT_S=2 "$NODE" "$SRV" < "$FX/mcp.in" > "$FX/mcp.out" 2>/dev/null
  "$NODE" - "$FX/mcp.out" "$NS" <<'JS' > "$FX/mcp.check" 2>&1
const fs = require('fs'); const [file, n] = process.argv.slice(2); const N = Number(n);
const msgs = fs.readFileSync(file, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
const by = (id) => msgs.find((m) => m.id === id);
const t = (id) => JSON.parse(by(id).result.content[0].text);
const out = [];
const chk = (c, m) => out.push((c ? 'ok   - ' : 'FAIL - ') + m);
const p1 = t(2);
chk(p1.total_items === N && p1.returned === 50 && p1.items.length === 50 && p1.next_offset === 50, `page 1 of ${N}: returned 50, next_offset 50`);
chk(p1.would_remove === N - 6 && p1.kept === 6, `summary covers the whole plan (would_remove ${p1.would_remove}, kept ${p1.kept})`);
chk(p1.items[0].action === 'remove' && p1.keep_reasons['probe-timeout'] === 6, 'remove items first; keep_reasons counts the 6 probe-timeouts');
const p2 = t(4);
chk(p2.offset === 10 && p2.returned === 50 && p2.next_offset === null && p2.items.every((i) => i.action === 'keep' || i.action === 'remove'), 'last page: next_offset null');
chk(p2.plan_id === p1.plan_id, 'plan_id is the same for the same removable set (paging does not change it)');
chk(msgs.filter((m) => m.method === 'notifications/progress' && m.params.progressToken === 'p1').length >= 2, 'notifications/progress sent for the progressToken');
chk(by(5).result.isError === true, 'limit 0 is refused');
const iPing = msgs.findIndex((m) => m.id === 3), iPlan = msgs.findIndex((m) => m.id === 2);
chk(iPing >= 0 && iPlan >= 0 && iPing < iPlan, 'ping is answered while the plan is still running');
console.log(out.join('\n')); process.exit(out.some((l) => l.startsWith('FAIL')) ? 1 : 0);
JS
  cat "$FX/mcp.check"
  NOK=$((NOK + $(grep -c '^ok' "$FX/mcp.check"))); FAILN=$((FAILN + $(grep -c '^FAIL' "$FX/mcp.check")))
  grep -q '^FAIL\|^ok' "$FX/mcp.check" || bad "MCP check crashed"
fi
echo ---; echo "pass=$NOK fail=$FAILN"; [ "$FAILN" = 0 ]
