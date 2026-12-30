#!/bin/bash
# hygiene-session-safety.test.sh — card JQ96IKNK security rework (delete logic and the run lock), against
# the REAL scripts/hygiene.sh in a throwaway HOME (Linux and macOS):
#
#   KNOWN-NEGATIVE  a stale session folder whose only repo is clean + pushed but which ALSO holds loose
#                   files beside it (a prompt, notes in a subfolder, a script, a .tgz, JSON output) → keep
#                   (loose-files-outside-repos); a hand-written apply is refused and every file survives
#   KNOWN-POSITIVE  the same folder holding only .DS_Store and __pycache__ beside the repo → remove
#   KNOWN-NEGATIVE  a clean pushed clone whose core.worktree points at ANOTHER (clean) tree while its own
#                   folder holds untracked work → keep unread (status would judge the wrong tree); the
#                   work survives a hand-written apply
#   KNOWN-NEGATIVE  a clean pushed clone that a repo OUTSIDE the folder borrows objects from (absolute, relative
#                   and symlinked alternates) → keep (clone-objects-borrowed); survives a hand-written apply,
#                   also when the borrower appears between plan and apply
#   KNOWN-POSITIVE  the borrower lives inside the same folder, or nobody borrows → remove
#   KNOWN-NEGATIVE  the borrower scan fails (one unreadable folder, or an unreadable alternates file) → keep
#                   (borrow-scan-failed); KNOWN-POSITIVE a folder that vanished during the scan does not fail it
#   KNOWN-NEGATIVE  `run`: a borrower made after plan's scan → keep (apply scans again, in the same process)
#   KNOWN-NEGATIVE  a file saved while apply scans for borrowers → the folder is kept (the scan precedes its checks)
#   KNOWN-NEGATIVE  the borrower sits in a session root reached through a symlink → keep (both roots scanned)
#   KNOWN-NEGATIVE  `run`: a session touched between plan and apply → its artifacts are kept (idle is re-read)
#   KNOWN-NEGATIVE  with HYG_LOCK unset the lock is per user: ${TMPDIR}/mac-agent-hygiene-<uid>.lock
#   KNOWN-NEGATIVE  an existing empty lock directory owned by another user is refused (rc 2), not taken over
#
# shellcheck disable=SC2015  # ok()/bad() always return 0, so A && ok || bad is safe here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="$HERE/../scripts/hygiene.sh"
for b in /usr/bin/find /usr/bin/du /usr/bin/sort /usr/bin/sed /usr/bin/awk /usr/bin/wc /bin/df /bin/rm /usr/bin/mktemp /usr/bin/id; do
  [ -x "$b" ] || { echo "SKIP: $b not found"; exit 0; }
done
GITBIN="$(command -v git)" || { echo "SKIP: git not found"; exit 0; }
[ -f "$HYG" ] || { echo "FAIL: $HYG not found"; exit 1; }

FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-session-safety.XXXXXX")" || exit 1
FX="$(cd "$FX" && pwd -P)"
trap 'rm -rf "$FX"' EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
git config --global init.defaultBranch main
git config --global advice.detachedHead false

CODE="$HOME/code"
export HYG_WT_ROOT="$CODE" HYG_WT_NESTED="wt" HYG_WT_DEPTH=3 HYG_SESSION_ROOT="$CODE/wt" HYG_SESSION_PARENT_BRANCH_OK=0
export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
export HYG_PW_GLOB="$HOME/pw-none-*" HYG_MODEL_CACHES="$HOME/mc-none" HYG_GRADLE_HOME="$HOME/gr-none"
export HYG_DEVICE_SUPPORT="$HOME/ds-none" HYG_SIM_DEVICES="$HOME/sims-none" HYG_ANDROID_HOME="$HOME/an-none" HYG_PKG_CACHES=""
export HYG_WT_AGE_DAYS=1 HYG_WT_MERGED_PR_CHECK=0 HYG_GIT="$GITBIN" HYG_GH=""
unset HYG_LOCK

PASS=0; FAILN=0
ok(){ PASS=$((PASS+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }
q(){ "$GITBIN" "$@" >/dev/null 2>&1 || { echo "setup failed: git $*"; exit 1; }; }
act(){ awk -F'\t' -v c="$1" -v p="$2" '$1==c && $5==p {print $2" "$4}' "$3"; }

ORIGIN="$FX/origin.git"; q init -q --bare "$ORIGIN"
# A session folder holding one clean, pushed full clone.
mksession(){ local s="$CODE/wt/$1"; mkdir -p "$s"; q clone -q "$ORIGIN" "$s/repo"
  echo "$1" > "$s/repo/f"; q -C "$s/repo" add f; q -C "$s/repo" commit -qm "$1"; q -C "$s/repo" push -q origin HEAD:refs/heads/"$1"; }

# --- loose files beside a clean pushed repo
mksession loose; L="$CODE/wt/loose"
echo "the prompt" > "$L/PROMPT.md"; mkdir -p "$L/notes"; echo '{"a":1}' > "$L/notes/result.json"
printf '#!/bin/sh\necho hi\n' > "$L/run.sh"; echo tgz > "$L/bundle.tgz"
mksession loose-deep; mkdir -p "$CODE/wt/loose-deep/out/a/b"; echo r > "$CODE/wt/loose-deep/out/a/b/report.txt"
# --- only regenerable junk beside the repo
mksession junk-only; J="$CODE/wt/junk-only"; echo x > "$J/.DS_Store"; mkdir -p "$J/__pycache__"; echo c > "$J/__pycache__/m.cpython-312.pyc"
# --- core.worktree redirect: status judges a clean copy elsewhere, the folder's own tree holds work
mksession redirect; RD="$CODE/wt/redirect/repo"
mkdir -p "$FX/elsewhere"; cp "$RD/f" "$FX/elsewhere/f"
q -C "$RD" config core.worktree "$FX/elsewhere"; echo "only copy" > "$RD/wip.txt"
find "$CODE" -exec touch -t 202001010000 {} + 2>/dev/null

PLAN="$FX/plan.tsv"
bash "$HYG" plan > "$PLAN" 2>"$FX/plan.err" || bad "plan exited non-zero: $(cat "$FX/plan.err")"
[ "$(act session-dirs "$L" "$PLAN")" = "keep loose-files-outside-repos" ] \
  && ok "loose files beside a clean pushed repo → keep" || bad "loose: '$(act session-dirs "$L" "$PLAN")'"
[ "$(act session-dirs "$CODE/wt/loose-deep" "$PLAN")" = "keep loose-files-outside-repos" ] \
  && ok "a loose file three folders down → keep" || bad "loose-deep: '$(act session-dirs "$CODE/wt/loose-deep" "$PLAN")'"
[ "$(act session-dirs "$J" "$PLAN")" = "remove stale-session-all-nested-pushed" ] \
  && ok "only .DS_Store and __pycache__ beside the repo → remove" || bad "junk-only: '$(act session-dirs "$J" "$PLAN")'"
[ "$(act session-dirs "$CODE/wt/redirect" "$PLAN" | cut -d' ' -f1)" = keep ] \
  && ok "core.worktree redirect → keep ($(act session-dirs "$CODE/wt/redirect" "$PLAN" | cut -d' ' -f2))" || bad "redirect: '$(act session-dirs "$CODE/wt/redirect" "$PLAN")'"

awk -F'\t' '$2=="remove"{print $1"\t"$5}' "$PLAN" > "$FX/apply.tsv"
printf 'session-dirs\t%s\nsession-dirs\t%s\nsession-dirs\t%s\n' "$L" "$CODE/wt/loose-deep" "$CODE/wt/redirect" >> "$FX/apply.tsv"   # hand-written: must be refused
bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
[ -f "$L/PROMPT.md" ] && [ -f "$L/notes/result.json" ] && [ -f "$L/run.sh" ] && [ -f "$L/bundle.tgz" ] && [ -f "$CODE/wt/loose-deep/out/a/b/report.txt" ] \
  && ok "apply refused the loose-file folders; every loose file survives" || bad "loose files lost: $(cat "$FX/apply.out")"
[ -f "$RD/wip.txt" ] && ok "apply refused the core.worktree folder; its work survives" || bad "redirect work lost: $(cat "$FX/apply.out")"
[ ! -e "$J" ] && ok "apply removed the junk-only session" || bad "junk-only still there: $(cat "$FX/apply.out")"

# --- borrowed objects (git clone --shared / alternates)
B="$CODE/borrowers"; mkdir -p "$B"
mksession lent-abs;   q clone -q --shared "$CODE/wt/lent-abs/repo" "$B/abs"
echo local > "$B/abs/l"; q -C "$B/abs" add l; q -C "$B/abs" commit -qm unpushed
mksession lent-rel;   q clone -q --shared "$CODE/wt/lent-rel/repo" "$B/rel"
echo "../../../../wt/lent-rel/repo/.git/objects" > "$B/rel/.git/objects/info/alternates"
mksession lent-link;  ln -s "$CODE/wt/lent-link" "$B/link"; q clone -q --shared "$CODE/wt/lent-link/repo" "$B/via"
echo "$B/link/repo/.git/objects" > "$B/via/.git/objects/info/alternates"
mksession lent-in;    q clone -q --shared "$CODE/wt/lent-in/repo" "$CODE/wt/lent-in/second"
q -C "$CODE/wt/lent-in/second" remote set-url origin "$ORIGIN"; q -C "$CODE/wt/lent-in/second" fetch -q origin
q -C "$CODE/wt/lent-in/second" branch -q --unset-upstream
mksession lent-none
mksession lent-late
q -C "$B/rel" log -1; q -C "$B/via" log -1   # both hand-written entries really are borrowed through
find "$CODE" -exec touch -h -t 202001010000 {} + 2>/dev/null
bash "$HYG" plan > "$PLAN" 2>"$FX/plan.err" || bad "plan exited non-zero: $(cat "$FX/plan.err")"
for n in abs rel link; do
  [ "$(act session-dirs "$CODE/wt/lent-$n" "$PLAN")" = "keep clone-objects-borrowed" ] \
    && ok "outside borrower ($n) → keep" || bad "lent-$n: '$(act session-dirs "$CODE/wt/lent-$n" "$PLAN")'"; done
for n in in none late; do
  [ "$(act session-dirs "$CODE/wt/lent-$n" "$PLAN")" = "remove stale-session-all-nested-pushed" ] \
    && ok "no outside borrower ($n) → remove" || bad "lent-$n: '$(act session-dirs "$CODE/wt/lent-$n" "$PLAN")'"; done
q clone -q --shared "$CODE/wt/lent-late/repo" "$B/late"   # after the plan
: > "$FX/apply.tsv"; for n in abs rel link in none late; do printf 'session-dirs\t%s\n' "$CODE/wt/lent-$n" >> "$FX/apply.tsv"; done
# an unreadable folder: the scan cannot vouch for anything (root reads through the mode, so skip there)
if [ "$(/usr/bin/id -u)" != 0 ]; then
  mkdir "$B/locked"; chmod 000 "$B/locked"
  bash "$HYG" plan > "$FX/plan2.tsv" 2>/dev/null; bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1; chmod 755 "$B/locked"
  [ "$(act session-dirs "$CODE/wt/lent-none" "$FX/plan2.tsv")" = "keep borrow-scan-failed" ] && [ -d "$CODE/wt/lent-none/repo" ] \
    && ok "a failed borrower scan → keep at plan and apply" || bad "failed scan: '$(act session-dirs "$CODE/wt/lent-none" "$FX/plan2.tsv")'"
  chmod 000 "$B/abs/.git/objects/info/alternates"; bash "$HYG" plan > "$FX/plan2.tsv" 2>/dev/null; chmod 644 "$B/abs/.git/objects/info/alternates"
  [ "$(act session-dirs "$CODE/wt/lent-none" "$FX/plan2.tsv")" = "keep borrow-scan-failed" ] \
    && ok "an unreadable alternates file → keep" || bad "unreadable alternates: '$(act session-dirs "$CODE/wt/lent-none" "$FX/plan2.tsv")'"
  grep -q "borrow scan: .*$B/locked.*Permission denied" "$HYG_LOG" && ok "the log names the path the scan failed on" || bad "failed scan not logged: $(tail -2 "$HYG_LOG")"
fi
bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
[ -d "$CODE/wt/lent-abs/repo" ] && [ -d "$CODE/wt/lent-rel/repo" ] && [ -d "$CODE/wt/lent-link/repo" ] && "$GITBIN" -C "$B/abs" log --format=%s | grep -qx unpushed \
  && ok "apply refused the borrowed clones; the borrower still reads its history" || bad "borrowed clone lost: $(cat "$FX/apply.out")"
[ -d "$CODE/wt/lent-late/repo" ] && ok "a borrower made after the plan is seen at apply" || bad "late borrower missed: $(cat "$FX/apply.out")"
[ ! -e "$CODE/wt/lent-in" ] && [ ! -e "$CODE/wt/lent-none" ] \
  && ok "apply removed the folder with an inside borrower and the one with none" || bad "still there: $(cat "$FX/apply.out")"

# --- find errors. A copy of the script whose borrow scan calls a stub: the real find, then these stderr lines and exit 1.
mksession vanish; V="$CODE/wt/vanish"; find "$V" -exec touch -h -t 202001010000 {} + 2>/dev/null
grep -q 'LC_ALL=C /usr/bin/find -H' "$HYG" && ok "the scan runs find with LC_ALL=C, so its errors can be read" || bad "the borrow scan lost LC_ALL=C"
sed "s#LC_ALL=C /usr/bin/find -H#LC_ALL=C $FX/find-stub -H#" "$HYG" > "$FX/hyg-stub.sh"
cmp -s "$HYG" "$FX/hyg-stub.sh" && bad "the scan's find line moved: the stub is not wired in"
stub_plan(){ { echo '#!/bin/bash'; echo '/usr/bin/find "$@"'; printf 'echo "%s" >&2\n' "$@"; echo 'exit 1'; } > "$FX/find-stub"; chmod +x "$FX/find-stub"
  bash "$FX/hyg-stub.sh" plan 2>/dev/null > "$PLAN"; act session-dirs "$V" "$PLAN"; }
GONE="find: $CODE/gone: No such file or directory"
[ "$(stub_plan "$GONE" "$GONE")" = "remove stale-session-all-nested-pushed" ] && grep -q "borrow scan: $GONE" "$HYG_LOG" \
  && ok "a folder that vanished during the scan is logged and does not fail it" || bad "vanished: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan "$GONE" "find: $CODE/x: No such file or directory: Permission denied")" = "keep borrow-scan-failed" ] \
  && ok "one permission error among vanished folders still fails the scan" || bad "mixed errors: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan "$GONE" "find: $B: No such file or directory")" = "keep borrow-scan-failed" ] \
  && ok "find calls a folder missing that is still there (moved mid-walk) → keep" || bad "present path accepted: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan "/usr/bin/find: '$CODE/gone': No such file or directory")" = "remove stale-session-all-nested-pushed" ] \
  && ok "GNU find's quoted path is read: gone → does not fail the scan" || bad "quoted gone: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan "/usr/bin/find: '$B': No such file or directory")" = "keep borrow-scan-failed" ] \
  && ok "GNU find's quoted path is read: still there → keep" || bad "quoted present: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan "find: fts_read: No such file or directory")" = "keep borrow-scan-failed" ] \
  && [ "$(stub_plan "find: '$CODE/g\\\\303': No such file or directory")" = "keep borrow-scan-failed" ] \
  && ok "an error line that names no readable path → keep" || bad "unparsed line accepted: '$(act session-dirs "$V" "$PLAN")'"
[ "$(stub_plan)" = "keep borrow-scan-failed" ] && ok "find exits 1 and prints nothing → keep" || bad "silent failure: '$(act session-dirs "$V" "$PLAN")'"
# A scan root that disappears: the session root is apart from the code root, which the stub moves away after the walk.
mkdir -p "$HOME/root-a" "$HOME/root-s"; mv "$V" "$HOME/root-s/vanish"; V="$HOME/root-s/vanish"
root_plan(){ HYG_WT_ROOT="$HOME/root-a" HYG_SESSION_ROOT="$HOME/root-s" stub_plan "$@"; }
[ "$(root_plan "$GONE")" = "remove stale-session-all-nested-pushed" ] && ok "control: both scan roots stay → remove" || bad "two roots: '$(act session-dirs "$V" "$PLAN")'"
{ echo '#!/bin/bash'; echo '/usr/bin/find "$@"'; echo "mv '$HOME/root-a' '$HOME/root-moved'"
  echo "echo 'find: $HOME/root-a: No such file or directory' >&2; exit 1"; } > "$FX/find-stub"
HYG_WT_ROOT="$HOME/root-a" HYG_SESSION_ROOT="$HOME/root-s" bash "$FX/hyg-stub.sh" plan 2>/dev/null > "$PLAN"
[ -d "$HOME/root-moved" ] && [ "$(act session-dirs "$V" "$PLAN")" = "keep borrow-scan-failed" ] \
  && ok "a scan root that disappears during the scan → keep" || bad "root gone: '$(act session-dirs "$V" "$PLAN")'"
rm -rf "$HOME/root-s" "$HOME/root-moved"

# --- nothing walks the folder between its check and the rm. Copies of the script whose du, or whose nested-repo walk, is a
# stub that saves an edit first. The walk stub does it on apply's 2nd walk: that is the check's own walk. If the walk for
# the parent repos came after the check again, it would be the 2nd and the edit would go with the rm.
late_edit(){ local e="$CODE/wt/$1" from="$2" real="$3" nth="$4"
  mksession "$1"; find "$e" -exec touch -h -t 202001010000 {} + 2>/dev/null; rm -f "$FX/walks"
  sed "s#$from#$FX/walk-stub\\1#" "$HYG" > "$FX/hyg-walk.sh"; cmp -s "$HYG" "$FX/hyg-walk.sh" && bad "$1: the stub is not wired in"
  { echo '#!/bin/bash'; echo "echo x >> '$FX/walks'"
    echo "[ \"\$(wc -l < '$FX/walks' | tr -d ' ')\" = $nth ] && echo 'only copy' >> '$e/repo/f'"; echo "exec $real \"\$@\""; } > "$FX/walk-stub"
  chmod +x "$FX/walk-stub"; printf 'session-dirs\t%s\n' "$e" > "$FX/apply.tsv"
  bash "$FX/hyg-walk.sh" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
  grep -q "only copy" "$e/repo/f" 2>/dev/null && ok "an edit saved during $5 survives apply" || bad "$1: edit lost: $(cat "$FX/apply.out")"
  rm -rf "$e"; }
late_edit edit-du '/usr/bin/du\( -sk\)' /usr/bin/du 1 "the sizing"
late_edit edit-walk '/usr/bin/find\( "$1" -mindepth 2 -name .git -print\)' /usr/bin/find 2 "the last nested-repo walk"

# --- `run` scans twice. plan and apply share one temp dir, so only apply's reset forces the second scan. The git stub
# makes the borrower on the first git call after a finished scan: plan is then already past run-a and checking run-b.
mksession run-a; mksession run-b; mkdir -p "$FX/tmp3"
find "$CODE/wt/run-a" "$CODE/wt/run-b" -exec touch -h -t 202001010000 {} + 2>/dev/null
cat > "$FX/git-late" <<STUB
#!/bin/bash
for a in "$FX/tmp3"/*/alternates.ok; do [ -e "\$a" ] && [ ! -e "$B/run-late" ] && "$GITBIN" clone -q --shared "$CODE/wt/run-a/repo" "$B/run-late" >/dev/null 2>&1; done
exec "$GITBIN" "\$@"
STUB
chmod +x "$FX/git-late"
TMPDIR="$FX/tmp3" HYG_GIT="$FX/git-late" bash "$HYG" run > "$FX/run.out" 2>&1
[ -d "$B/run-late" ] && [ -d "$CODE/wt/run-a/repo" ] && [ ! -e "$CODE/wt/run-b" ] \
  && grep -q "refused \[session-dirs\] reason=clone-objects-borrowed path=$CODE/wt/run-a" "$HYG_LOG" \
  && ok "run: a borrower made after plan's scan is seen by apply's own scan" || bad "second scan missing: $(tail -6 "$HYG_LOG")"

# --- work saved during apply's scan. The lsof stub is the clock: apply reads cwds right after the scan, so the first
# call that finds the scan result (alternates.ok) saves the edit. A scan run after the checks never gives it that moment.
mksession mid-edit; M="$CODE/wt/mid-edit"; mkdir -p "$FX/tmp2"
find "$M" -exec touch -h -t 202001010000 {} + 2>/dev/null
cat > "$FX/lsof-edit" <<STUB
#!/bin/bash
for a in "$FX/tmp2"/*/alternates.ok; do [ -e "\$a" ] && [ ! -e "$FX/edited" ] && { echo "only copy" >> "$M/repo/f"; : > "$FX/edited"; }; done
printf 'p1\nn/\n'
STUB
chmod +x "$FX/lsof-edit"; printf 'session-dirs\t%s\n' "$M" > "$FX/apply.tsv"
TMPDIR="$FX/tmp2" HYG_LSOF="$FX/lsof-edit" bash "$HYG" apply "$FX/apply.tsv" > "$FX/apply.out" 2>&1
[ -e "$FX/edited" ] && grep -q "only copy" "$M/repo/f" 2>/dev/null \
  && ok "an edit saved as the borrower scan ends survives apply" || bad "edit lost or scan not first: $(cat "$FX/apply.out")"

# --- a session root under the code root by name only
mkdir -p "$HOME/ext-real/wt"; ln -s "$HOME/ext-real" "$CODE/ext"; X="$CODE/ext/wt"
mksession linked-root; mv "$CODE/wt/linked-root" "$HOME/ext-real/wt/lent"
mkdir "$HOME/ext-real/wt/user"; q clone -q --shared "$X/lent/repo" "$HOME/ext-real/wt/user/repo"
echo local > "$X/user/repo/l"; q -C "$X/user/repo" add l; q -C "$X/user/repo" commit -qm unpushed
mkdir "$X/free"; q clone -q -b linked-root "$ORIGIN" "$X/free/repo"
find "$HOME/ext-real" -exec touch -h -t 202001010000 {} + 2>/dev/null
HYG_SESSION_ROOT="$X" bash "$HYG" plan > "$PLAN" 2>"$FX/plan.err" || bad "plan exited non-zero: $(cat "$FX/plan.err")"
[ "$(act session-dirs "$X/lent" "$PLAN")" = "keep clone-objects-borrowed" ] \
  && ok "borrower in a session root behind a symlink → keep" || bad "linked root: '$(act session-dirs "$X/lent" "$PLAN")'"
[ "$(act session-dirs "$X/free" "$PLAN")" = "remove stale-session-all-nested-pushed" ] \
  && ok "an unborrowed clone in that same root → remove" || bad "linked root free: '$(act session-dirs "$X/free" "$PLAN")'"

# --- `run` re-reads the idle answer. The stub touches the session on its second call, which is apply's.
mksession idle-two; I="$CODE/wt/idle-two"; echo dist > "$I/repo/.gitignore"; q -C "$I/repo" add .gitignore; q -C "$I/repo" commit -qm ig
mkdir "$I/repo/dist"; echo built > "$I/repo/dist/o.js"; echo '{}' > "$I/repo/package.json"
find "$I" -exec touch -h -t 202001010000 {} + 2>/dev/null
cat > "$FX/lsof-touch" <<STUB
#!/bin/bash
echo x >> "$FX/calls"; [ "\$(wc -l < "$FX/calls" | tr -d ' ')" = 2 ] && touch "$I/repo/f"
printf 'p1\nn/\n'
STUB
chmod +x "$FX/lsof-touch"
HYG_LSOF="$FX/lsof-touch" bash "$HYG" plan > "$PLAN" 2>/dev/null; rm -f "$FX/calls"
[ "$(act build-artifacts "$I/repo/dist" "$PLAN" | cut -d' ' -f1)" = remove ] \
  && ok "control: an idle session's dist/ → remove" || bad "idle-two: '$(act build-artifacts "$I/repo/dist" "$PLAN")'"
TMPDIR="$FX/tmp2" HYG_LSOF="$FX/lsof-touch" bash "$HYG" run > "$FX/run.out" 2>&1
[ "$(wc -l < "$FX/calls" | tr -d ' ')" -ge 2 ] && [ -f "$I/repo/dist/o.js" ] \
  && ok "run: a session touched after plan keeps its dist/" || bad "idle answer reused: $(tail -5 "$HYG_LOG")"

# --- the run lock
UIDN="$(/usr/bin/id -u)"; mkdir -p "$FX/tmp"
mkdir "$FX/tmp/mac-agent-hygiene-$UIDN.lock"          # fresh: a run of THIS user holds it
TMPDIR="$FX/tmp" bash "$HYG" run >/dev/null 2>&1
grep -q "skipped: previous run still holds $FX/tmp/mac-agent-hygiene-$UIDN.lock" "$HYG_LOG" && [ ! -e "$FX/tmp/mac-agent-hygiene.lock" ] \
  && ok "HYG_LOCK unset → per-user lock \$TMPDIR/mac-agent-hygiene-<uid>.lock" || bad "default lock is not per user: $(tail -3 "$HYG_LOG")"
rmdir "$FX/tmp/mac-agent-hygiene-$UIDN.lock" 2>/dev/null
FOREIGN=""
for c in /var/empty /usr/share/empty; do
  [ -d "$c" ] && [ ! -L "$c" ] && [ ! -O "$c" ] && [ -z "$(ls -A "$c" 2>/dev/null)" ] && { FOREIGN="$c"; break; }
done
if [ -n "$FOREIGN" ]; then
  HYG_LOCK="$FOREIGN" bash "$HYG" run >/dev/null 2>&1; rc=$?
  [ "$rc" = 2 ] && grep -q "run refused: $FOREIGN .*not owned" "$HYG_LOG" \
    && ok "an empty lock dir another user owns ($FOREIGN) → refused (rc=2)" || bad "foreign lock not refused (rc=$rc): $(tail -2 "$HYG_LOG")"
else ok "foreign-lock: SKIP (no empty directory owned by another user on this host)"; fi

echo "---"; echo "pass=$PASS fail=$FAILN"
[ "$FAILN" = 0 ]
