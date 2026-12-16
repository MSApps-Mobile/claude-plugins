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
#   KNOWN-NEGATIVE  HYG_GH / HYG_GIT in the file are refused: they name the program the cleaner runs, so a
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
unset HYG_WT_AGE_DAYS HYG_GIT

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
printf 'HYG_GH=%s\nHYG_GIT=%s\n' "$FX/evil" "$FX/evil" > "$CONF"
rc=$(run -u HYG_GH -u HYG_GIT)
[ "$(line gh)" != "$FX/evil" ] && ok "HYG_GH from the file is not used (gh=$(line gh))" || bad "HYG_GH taken from the config file"
[ "$(line git)" != "$FX/evil" ] && ok "HYG_GIT from the file is not used (git=$(line git))" || bad "HYG_GIT taken from the config file"
grep -q "config key refused for HYG_GH" "$FX/err" && grep -q "config key refused for HYG_GIT" "$FX/err" \
  && ok "HYG_GH and HYG_GIT refused and named" || bad "HYG_GH/HYG_GIT not named on stderr"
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

echo "# $PASS passed, $FAILN failed"
[ "$FAILN" = 0 ]
