#!/bin/bash
# ╔═══════════════════════════════════════════════════╗
# ║  gha-escape.sh                                    ║
# ║  Escapes a value before a script prints it to a   ║
# ║  GitHub Actions log, and writes step outputs      ║
# ║  that refuse a CR or LF value                     ║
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

# Usage (sourced, not run):
#   gha_set_outputs plugin_file "$OUTPUT_FILE" plugin_version "$VERSION" || exit 1
#
# Writes NAME=VALUE lines to $GITHUB_OUTPUT for step chaining. The runner reads
# that file one line at a time and decodes nothing, so a value carrying CR or
# LF would end its line early and the rest would be read as an output of its
# own, in a step that holds a write token. Escaping cannot fix that, so such a
# value is refused: the function prints one ::error:: line that names the
# output (never the value) and returns 1. Every pair is checked before the
# first write, so a refusal leaves no key written. The check runs even when
# GITHUB_OUTPUT is unset (a local run); then nothing is written.
gha_set_outputs() {
  if (( $# == 0 || $# % 2 != 0 )); then
    echo "::error::refusing to write GitHub Actions output: gha_set_outputs takes NAME VALUE pairs"
    return 1
  fi
  local i j name value lines=""
  for (( i = 1; i < $#; i += 2 )); do
    j=$((i + 1))
    name="${!i}"
    value="${!j}"
    if [[ ! "$name" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]]; then
      echo "::error::refusing to write GitHub Actions output: the output name is not [A-Za-z_][A-Za-z0-9_-]*"
      return 1
    fi
    case "$value" in
      *$'\r'* | *$'\n'*)
        echo "::error::refusing to write GitHub Actions output '$name': the value contains a CR or LF character"
        return 1
        ;;
    esac
    lines+="$name=$value"$'\n'
  done
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s' "$lines" >> "$GITHUB_OUTPUT" 2>/dev/null || true
  fi
}
