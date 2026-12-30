#!/bin/bash
# hygiene-config-is-data.test.sh — config.env is DATA, never run (card 4FEvw4Ov; Giora outside review
# 2026-11-05, finding 3).
#
# The LaunchAgent runs hygiene.sh hourly and it holds `rm -rf`. It used to `. "$CONF"`, so any process that
# could write ~/.config/mac-agent-hygiene/config.env got code execution inside the cleaner. Against the REAL
# scripts/hygiene.sh, under /bin/bash (macOS bash 3.2, what launchd runs; GNU bash on the Linux runner):
#
#   KNOWN-NEGATIVE  a bare command line in config.env does not run (canary file never appears)
#   KNOWN-NEGATIVE  KEY=$(cmd), KEY=`cmd`, KEY=v; cmd and KEY=v cmd do not run, and are refused on stderr
#   KNOWN-NEGATIVE  a key outside the HYG_ settings is ignored (named on stderr)
#   KNOWN-NEGATIVE  a refused line, an unknown key or an unreadable file makes plan / apply / run exit 2 and remove
#                   nothing (real worktree and plugin clone); the same tree IS removed with a valid config
#   KNOWN-NEGATIVE  HYG_GH / HYG_GIT / HYG_LSOF in the file are refused: they name the program the cleaner runs, so a
#                   config line could point them at a script (environment only)
#   KNOWN-NEGATIVE  $HOMEDIR (any $ other than $HOME / ${HOME}) is refused
#   KNOWN-POSITIVE  a plain HYG_ value is still read: HYG_WT_AGE_DAYS=abc makes the script exit 2
#                   ("age settings must be integers"), which proves the file was loaded
#   KNOWN-POSITIVE  quoted values and `export KEY=...` are read the same way
#   KNOWN-POSITIVE  the README's and SKILL.md's example blocks (trailing # comments, "$HOME/a $HOME/b") are read whole,
#                   with no refusal; ~/, $HOME/ and ${HOME}/ expand to $HOME
#   KNOWN-POSITIVE  the environment still wins over the file
#
# Needs the absolute-path tools hygiene.sh calls; prints SKIP without them. Nothing here touches the real HOME.
# shellcheck disable=SC2015  # ok()/bad() always return 0, so A && ok || bad is safe here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
HYG="$HERE/../scripts/hygiene.sh"
README="$HERE/../README.md"
for b in /bin/bash /usr/bin/find /usr/bin/du /usr/bin/sort /usr/bin/sed /usr/bin/awk /usr/bin/wc /bin/df /bin/rm /usr/bin/mktemp /usr/bin/env; do
  [ -x "$b" ] || { echo "SKIP: $b not found"; exit 0; }
done
[ -f "$HYG" ] || { echo "FAIL: $HYG not found"; exit 1; }

FX="$(mktemp -d "${TMPDIR:-/tmp}/hygiene-conf.XXXXXX")" || exit 1
trap 'rm -rf "$FX"' EXIT
export HOME="$FX/home" XDG_CONFIG_HOME="$FX/home/.config"
mkdir -p "$XDG_CONFIG_HOME/mac-agent-hygiene"
CONF="$XDG_CONFIG_HOME/mac-agent-hygiene/config.env"
export HYG_LOG="$FX/hygiene.log" HYG_DERIVED_DATA="$HOME/dd-none" HYG_PLUGIN_CACHE="$HOME/pc-none"
export HYG_PW_GLOB="$HOME/pw-none-*" HYG_MODEL_CACHES="$HOME/mc-none" HYG_WT_ROOT="$HOME/wt-none"
export HYG_WT_MERGED_PR_CHECK=0 HYG_GH=/usr/bin/false
unset HYG_WT_AGE_DAYS HYG_GIT HYG_LSOF

PASS=0; FAILN=0
ok(){ PASS=$((PASS+1)); echo "ok   - $1"; }
bad(){ FAILN=$((FAILN+1)); echo "FAIL - $1"; }
# run [env -u NAME ...]: hygiene.sh status under /bin/bash; stdout/stderr to $FX/out, $FX/err; echoes the rc.
run(){ /usr/bin/env "$@" /bin/bash "$HYG" status >"$FX/out" 2>"$FX/err"; echo $?; }
line(){ /usr/bin/awk -F'\t' -v k="$1" '$1==k{print $2; exit}' "$FX/out"; }

# --- 1. nothing in the file runs -------------------------------------------------------------------------
cat > "$CONF" <<EOF
touch "$FX/pwned-bare"
HYG_MODEL_CACHES=\$(touch "$FX/pwned-subst")
HYG_PW_GLOB=\`touch "$FX/pwned-tick"\`
HYG_DERIVED_DATA=/tmp; touch "$FX/pwned-semi"
HYG_WT_DEPTH=3 touch "$FX/pwned-trail"
HYG_PLUGIN_CACHE="/tmp" && touch "$FX/pwned-and"
EVIL_KEY=1
EOF
rc=$(run)
for c in bare subst tick semi trail and; do
  [ -e "$FX/pwned-$c" ] && bad "config line ran ($c)" || ok "config line did not run ($c)"
done
grep -q "config value refused for HYG_MODEL_CACHES" "$FX/err" && ok "\$(…) value refused and named" || bad "\$(…) not named on stderr"
grep -q "config value refused for HYG_PW_GLOB" "$FX/err" && ok "backtick value refused and named" || bad "backtick not named on stderr"
grep -q "config value refused for HYG_WT_DEPTH (text after the value" "$FX/err" && ok "trailing command after a value refused" || bad "trailing command not refused"
grep -q "config value refused for HYG_PLUGIN_CACHE (text after the value" "$FX/err" && ok "&& after a quoted value refused" || bad "&& after a quoted value not refused"
grep -q "config key ignored (not one of the HYG_ settings): EVIL_KEY" "$FX/err" && ok "unknown key named" || bad "unknown key not named"
grep -q "not KEY=VALUE" "$FX/err" && ok "bare command line named" || bad "bare command line not named"

# --- 2. HYG_GH / HYG_GIT are environment-only: a config line cannot choose the program the cleaner runs ---
printf '#!/bin/sh\ntouch "%s/pwned-prog"\n' "$FX" > "$FX/evil"; chmod 700 "$FX/evil"
printf 'HYG_GH=%s\nHYG_GIT=%s\nHYG_LSOF=%s\n' "$FX/evil" "$FX/evil" "$FX/evil" > "$CONF"
rc=$(run -u HYG_GH -u HYG_GIT)
[ "$(line gh)" != "$FX/evil" ] && ok "HYG_GH from the file is not used (gh=$(line gh))" || bad "HYG_GH taken from the config file"
[ "$(line git)" != "$FX/evil" ] && ok "HYG_GIT from the file is not used (git=$(line git))" || bad "HYG_GIT taken from the config file"
grep -q "config key refused for HYG_GH" "$FX/err" && grep -q "config key refused for HYG_GIT" "$FX/err" \
  && ok "HYG_GH and HYG_GIT refused and named" || bad "HYG_GH/HYG_GIT not named on stderr"
printf 'HYG_JQ=%s\n' "$FX/evil" > "$CONF"; rc=$(run); mv "$FX/err" "$FX/err-jq"
grep -q "config key refused for HYG_JQ" "$FX/err-jq" && ok "HYG_JQ refused and named" || bad "HYG_JQ not named on stderr"
printf 'HYG_LSOF=%s\n' "$FX/evil" > "$CONF"; rc=$(run)
grep -q "config key refused for HYG_LSOF" "$FX/err" && ok "HYG_LSOF refused and named" || bad "HYG_LSOF not named on stderr"
[ -e "$FX/pwned-prog" ] && bad "config-named program ran" || ok "config-named program did not run"
rc=$(run HYG_GH="$FX/evil-env")
[ "$(line gh)" = "$FX/evil-env" ] && ok "HYG_GH from the environment still wins" || bad "env HYG_GH not honoured (gh=$(line gh))"

# --- 3. the file is still read ---------------------------------------------------------------------------
printf 'HYG_WT_AGE_DAYS=abc\n' > "$CONF"
rc=$(run)
[ "$rc" = 2 ] && grep -q "age settings must be integers" "$FX/err" && ok "plain HYG_ value is read (exit 2 on abc)" || bad "plain value not read (rc=$rc)"

printf 'export HYG_WT_AGE_DAYS="abc"\n' > "$CONF"
rc=$(run)
[ "$rc" = 2 ] && ok "export + quoted value is read" || bad "export/quoted value not read (rc=$rc)"

printf "# comment\n\n  HYG_WT_AGE_DAYS='3'   # trailing comment\r\n" > "$CONF"
rc=$(run)
[ "$rc" = 0 ] && [ -n "$(line worktrees_idle_over_3d)" ] && ok "quoted integer with comment and CRLF is read (idle_over_3d)" || bad "valid value rejected (rc=$rc): $(head -c 200 "$FX/err")"

rc=$(run HYG_WT_AGE_DAYS=9)
[ -n "$(line worktrees_idle_over_9d)" ] && ok "environment wins over the file" || bad "environment did not win"

# The documented example blocks (README and SKILL.md), verbatim, must load with no refusal: they have trailing
# comments and a two-path "$HOME/a $HOME/b" value, which a strict first draft refused.
for doc in "$README" "$HERE/../skills/mac-agent-hygiene/SKILL.md"; do
  d="$(basename "$doc")"
  /usr/bin/awk '/mac-agent-hygiene\/config\.env`/{f=1;next} f&&/^```bash/{g=1;next} g&&/^```/{exit} g' "$doc" > "$CONF"
  [ -s "$CONF" ] && ok "$d config block extracted ($(/usr/bin/wc -l < "$CONF" | tr -d ' ') lines)" || bad "$d config block not found"
  rc=$(run)
  [ "$rc" = 0 ] && ok "$d example loads (rc=0)" || bad "$d example rc=$rc: $(head -c 300 "$FX/err")"
  grep -q "config" "$FX/err" && bad "$d example produced a config warning: $(head -c 300 "$FX/err")" || ok "$d example: no config warning"
  [ -n "$(line worktrees_idle_over_7d)" ] && ok "$d HYG_WT_AGE_DAYS=7 read through its trailing comment" || bad "$d HYG_WT_AGE_DAYS not read"
done

# --- 4. $HOME is the only expansion ----------------------------------------------------------------------
# shellcheck disable=SC2088,SC2016  # these are literal config-file text, expanded by hygiene.sh, not here
for form in '~/logs/a.log' '"$HOME/logs/a.log"' '${HOME}/logs/a.log' "'\$HOME/logs/a.log'"; do
  printf 'HYG_LOG=%s\n' "$form" > "$CONF"
  rc=$(run -u HYG_LOG)
  [ "$(line log)" = "$HOME/logs/a.log" ] && ok "HYG_LOG=$form expands to \$HOME/logs/a.log" || bad "HYG_LOG=$form read as '$(line log)'"
done
printf 'HYG_LOG="$HOMEDIR/a.log"\n' > "$CONF"
rc=$(run -u HYG_LOG)
grep -q "config value refused for HYG_LOG (expansion" "$FX/err" && [ "$(line log)" != "$HOME/a.log" ] \
  && ok "\$HOMEDIR is refused, not half-expanded" || bad "\$HOMEDIR accepted (log=$(line log))"

# --- 5. a refused line stops the cleaner; it never falls back to a broader default -------------------------
# A real pushed worktree, idle 10 days, and an old plugin clone. Default age is 7 days, so a dropped
# `HYG_WT_AGE_DAYS=30 ...` line would remove the worktree.
GITBIN="$(command -v git)"
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
q(){ "$GITBIN" "$@" >/dev/null 2>&1 || { echo "setup failed: git $*"; exit 1; }; }
printf '#!/bin/bash\nexit 0\n' > "$FX/lsof"; chmod 700 "$FX/lsof"   # a lister that sees no process cwd
CODE="$HOME/code"; WT="$CODE/agent-wt-1"; PC="$HOME/pc"; CLONE="$PC/temp_git_1"
q init -q --bare "$FX/origin.git"; q clone -q "$FX/origin.git" "$CODE/demo"
q -C "$CODE/demo" commit -q --allow-empty -m initial; q -C "$CODE/demo" push -q origin HEAD:main
fixture(){ [ -d "$WT" ] || { q -C "$CODE/demo" fetch -q origin; q -C "$CODE/demo" worktree add -q --detach "$WT" origin/main; }
  mkdir -p "$CLONE"; echo x > "$WT/.keep-age"; rm -f "$WT/.keep-age"
  /usr/bin/find "$WT" "$CLONE" -exec touch -t 202601010000 {} +; }
# hyg COMMAND [ARG]: the real script with no HYG_WT_* in the environment, so the file decides.
hyg(){ /usr/bin/env -u HYG_WT_ROOT HYG_GIT="$GITBIN" HYG_LSOF="$FX/lsof" HYG_PLUGIN_CACHE="$PC" /bin/bash "$HYG" "$@" >"$FX/out" 2>"$FX/err"; echo $?; }
kept(){ [ -d "$WT" ] && [ -d "$CLONE" ]; }
printf 'worktrees\t%s\nplugin-clones\t%s\n' "$WT" "$CLONE" > "$FX/plan.tsv"

# shellcheck disable=SC2016  # literal config-file text
for bad_line in 'HYG_WT_AGE_DAYS=30 ; keep a month' 'HYG_WT_GLOB="${USER}-wt-*"' 'HYG_WT_ROOT=$HOME/code/$USER' \
                'HYG_WT_AGE_DAY=30' 'HYG_WT_AGE_DAYS 30' "HYG_WT_AGE_DAYS='30" 'HYG_WT_AGE_DAYS="30' 'HYG_LSOF=/usr/bin/true'; do
  fixture; printf '%s\nHYG_WT_DEPTH=3\n' "$bad_line" > "$CONF"   # a good last line must not clear the refusal
  for cmd in plan run apply; do
    if [ "$cmd" = apply ]; then rc=$(hyg apply "$FX/plan.tsv"); else rc=$(hyg "$cmd"); fi
    [ "$rc" = 2 ] && [ ! -s "$FX/out" ] && kept && grep -q "nothing done" "$FX/err" \
      && ok "$cmd stops on: $bad_line" || bad "$cmd did not stop on: $bad_line (rc=$rc, kept=$(kept && echo yes || echo no))"
  done
done
grep -q "config has refused lines, nothing done (run)" "$HYG_LOG" && ok "the refusal is in the hygiene log" || bad "the refusal is not in the hygiene log"
rc=$(hyg status); [ "$rc" = 0 ] && [ "$(line config)" = refused ] && ok "status still reports, config=refused" || bad "status on a refused config: rc=$rc config=$(line config)"

# exists but cannot be read: a folder, a dangling link, a named pipe (must not hang), no permission
unreadable(){ fixture; for cmd in run status; do rc=$(hyg "$cmd")
    [ "$rc" = 2 ] && kept && grep -q "cannot be read" "$FX/err" && ok "$cmd exits 2: $1" || bad "$cmd on $1: rc=$rc"; done; }
rm -f "$CONF"; mkdir "$CONF"; unreadable "config is a folder"; rmdir "$CONF"
ln -s "$FX/nowhere" "$CONF"; unreadable "config is a dangling link"; rm -f "$CONF"
mkfifo "$CONF"; unreadable "config is a named pipe"; rm -f "$CONF"
printf 'HYG_WT_AGE_DAYS=30\n' > "$CONF"
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$CONF"; unreadable "no read permission on the file"; chmod 600 "$CONF"
  chmod 000 "${CONF%/*}"; unreadable "no access to its folder"; chmod 700 "${CONF%/*}"
  chmod 000 "$XDG_CONFIG_HOME"; unreadable "no access to the folder above"; chmod 700 "$XDG_CONFIG_HOME"
fi

# Known-positives: the same tree under configs that load.
fixture; printf 'HYG_WT_AGE_DAYS=99999\n' > "$CONF"; rc=$(hyg run)
[ "$rc" = 0 ] && [ -d "$WT" ] && [ ! -d "$CLONE" ] && ok "a valid longer age keeps the worktree, run still cleans" || bad "valid config: rc=$rc"
fixture; printf 'HYG_WT_AGE_DAYS=7\n' > "$CONF"; rc=$(hyg run)
[ "$rc" = 0 ] && [ ! -d "$WT" ] && ok "a valid 7-day config removes the worktree (the fixture is removable)" || bad "fixture not removable, so the keeps above prove nothing (rc=$rc): $(cat "$FX/out")"
fixture; rm -f "$CONF"; rc=$(hyg run)
[ "$rc" = 0 ] && [ ! -d "$WT" ] && ok "no config file still means defaults" || bad "no config file: rc=$rc: $(cat "$FX/out")"
rm -rf "${CONF%/*}"; rc=$(hyg status)
[ "$rc" = 0 ] && [ "$(line config)" = none ] && ok "no config folder is config=none" || bad "no config folder: rc=$rc config=$(line config)"

echo "# $PASS passed, $FAILN failed"
[ "$FAILN" = 0 ]
