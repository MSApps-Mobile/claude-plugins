#!/bin/bash
# ╔═══════════════════════════════════════════════════╗
# ║  gha-escape.sh                                    ║
# ║  Escapes a value before a script prints it to a   ║
# ║  GitHub Actions log                               ║
# ╚═══════════════════════════════════════════════════╝
#
# Usage (sourced, not run):
#   source "$SCRIPT_DIR/gha-escape.sh"
#   echo "::error::$(gha_escape "plugin.json not found: $PLUGIN_JSON")"
#
# Card qn7w3OsR: GitHub reads every log line that starts with "::" as a
# workflow command. A value with a newline in it (a checkout path, a version
# read from plugin.json, an argument) could start a line of its own and run
# "::set-output", "::error::" or any other command from a step that holds a
# write token. gha_escape turns % into %25, CR into %0D and LF into %0A, the
# same escaping the GitHub Actions toolkit applies to command data, so the
# value stays on the line the script meant to print. One copy of this helper,
# sourced by every release script that prints a value it does not control.

gha_escape() {
  local s="$*"
  s="${s//\%/%25}"
  s="${s//$'\r'/%0D}"
  s="${s//$'\n'/%0A}"
  printf '%s' "$s"
}
