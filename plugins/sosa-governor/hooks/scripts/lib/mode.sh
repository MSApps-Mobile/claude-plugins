#!/bin/bash
# SOSA Governor — the ONE mode predicate, sourced by every hook.
#
#   sosa_mode <mode.json path>   prints "enforce" or "report-only"
#
# Only the exact value "enforce" enforces. A missing, unreadable or malformed
# file, a missing key, or any other value is "report-only". Never fails: safe
# under `set -euo pipefail` in the caller.
#
# No jq on PATH: the value is read with bash
# alone, so an enforce host does not drop to report-only when jq is missing.
# Uses no external command, so it works with an empty PATH.

sosa_mode() {
  local file="${1:-}" value="" raw="" jq_ok=0
  if [[ -n "$file" && -r "$file" ]]; then
    if command -v jq >/dev/null 2>&1 && value="$(jq -r '.mode // empty' "$file" 2>/dev/null)"; then
      jq_ok=1
    fi
    # An empty answer from a non-empty file is a failed read too (a jq stub
    # that exits 0 and prints nothing): check it
    # with bash before calling it report-only.
    if [[ "$jq_ok" == "1" && -z "$value" && -s "$file" ]]; then
      jq_ok=0
    fi
    # jq missing, or present but failing (a broken install or a stub): read the
    # value with bash alone instead of trusting an empty answer as report-only.
    if [[ "$jq_ok" != "1" ]]; then
      value=""
      raw="$(<"$file")" 2>/dev/null || raw=""
      if [[ "$raw" =~ \"mode\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]]; then
        value="${BASH_REMATCH[1]}"
      fi
    fi
  fi
  if [[ "$value" == "enforce" ]]; then
    echo "enforce"
  else
    echo "report-only"
  fi
}
