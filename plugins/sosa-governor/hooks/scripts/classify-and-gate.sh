#!/bin/bash
# SOSA Governor — PreToolUse Hook
# Classifies MCP tool calls by impact level, writes one JSONL audit line per
# call, and (only in enforce mode) gates high-impact actions.
#
# Mode: read from the file lib/mode.sh names (the data folder's mode.json when a
# person chose one, otherwise config/mode.json).
#   report-only (the DEFAULT: file missing, unreadable, or any value other than
#               exactly "enforce") = never exit 2. A call enforce would deny is
#               logged with decision "would_deny" and allowed (exit 0).
#   enforce     = a high-impact call is logged "denied" and exits 2.
#
# No computed score widens anything: a high-impact call is judged only by
# config/impact-registry.json and the mode. To allow a tool, a person
# reclassifies it in the registry after reading audit/.
#
# Exit codes:
#   0 = allow (low/medium impact, or any call in report-only)
#   2 = deny  (enforce mode only: high-impact)
#
# Reads JSON from stdin with: tool_name, tool_input, session_id, transcript_path

set -euo pipefail

# The audit log is readable by its owner only.
umask 077

# Paths come from bash parameter expansion, not dirname, so the mode is known
# even when PATH holds no external tools.
HOOK_DIR="${0%/*}"
[[ "$HOOK_DIR" == "$0" ]] && HOOK_DIR="."
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$HOOK_DIR/../..}"
REGISTRY="$PLUGIN_ROOT/config/impact-registry.json"
MODE_FILE=""
AUDIT_DIR="$PLUGIN_ROOT/audit"

# MODE is set before the traps, so the EXIT trap never reads an unbound name
# under set -u. It is filled from lib/mode.sh right after the traps below.
MODE=""

# --- FAIL-SAFE ---
# Only exit 2 blocks a tool call; any other non-zero lets it run. Under set -e a
# failed jq, an unwritable audit file or a missing command used to end the hook
# with 1, 2 or 127, so enforce let the call through and report-only could block.
# Every run that ends before a decision now fails CLOSED in enforce (exit 2) and
# OPEN in report-only (exit 0). A decision sets SOSA_DECIDED=1 right before its
# exit, so a failed audit write before that point is caught too.
SOSA_DECIDED=0
sosa_fail_safe() {
  local rc=$?
  if [[ "$SOSA_DECIDED" == "1" ]]; then
    exit "$rc"
  fi
  if [[ -z "$MODE" ]]; then
    # lib/mode.sh is missing or broken, so
    # sosa_mode cannot answer. Look for the exact value "enforce" with bash
    # alone; anything else stays report-only, as sosa_mode would read it.
    # The same two places, in the same order, as sosa_mode_file.
    local raw="" file="${CLAUDE_PLUGIN_DATA:-}/mode.json"
    if [[ -z "${CLAUDE_PLUGIN_DATA:-}" || ! ( -e "$file" || -L "$file" ) ]]; then
      file="$PLUGIN_ROOT/config/mode.json"
    fi
    raw="$(<"$file")" 2>/dev/null || raw=""
    if [[ "$raw" =~ \"mode\"[[:space:]]*:[[:space:]]*\"enforce\" ]]; then
      MODE="enforce"
    fi
  fi
  if [[ "$MODE" == "enforce" ]]; then
    echo "SOSA Governor: the hook failed (exit $rc) before a decision; enforce mode fails closed, so this call is blocked." >&2
    exit 2
  fi
  echo "SOSA Governor: the hook failed (exit $rc) before a decision; report-only mode lets this call run." >&2
  exit 0
}
trap sosa_fail_safe EXIT
# A hook killed by a signal (its timeout sends SIGTERM) used to exit 143 and let
# the call run. Exit with a non-decision code so the EXIT trap fails it safe.
# SIGKILL cannot be trapped; nothing a script does can cover it.
trap 'exit 143' TERM
trap 'exit 130' INT
trap 'exit 129' HUP

# --- MODE ---
# The mode predicate lives in lib/mode.sh (one copy for every hook). It is
# sourced AFTER the traps: a missing or broken
# file ends the run undecided, and the EXIT trap fails it safe.
# shellcheck source=lib/mode.sh
source "$HOOK_DIR/lib/mode.sh"
MODE_FILE="$(sosa_mode_file "$PLUGIN_ROOT")"
MODE="$(sosa_mode "$MODE_FILE")"

mkdir -p "$AUDIT_DIR"

# Read hook input from stdin
INPUT=$(cat)
# A non-string tool_name reads as empty, and empty is never a decision.
# tool_input is never read here: it can hold passwords, message text and client
# data, and field names can be data too in a free-form input. No jq filter below
# may touch it, and jq's own errors are dropped.
TOOL_NAME=$(printf '%s' "$INPUT" | jq -r '.tool_name | if type == "string" then . else empty end' 2>/dev/null)
SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id | if type == "string" then . else "unknown" end' 2>/dev/null)

# An empty or missing tool_name is not a built-in tool: leave it undecided so
# the EXIT trap fails it safe.
if [[ -z "$TOOL_NAME" ]]; then
  exit 1
fi

# Skip non-MCP tools (let built-in tools through)
if [[ ! "$TOOL_NAME" =~ ^mcp__ ]]; then
  SOSA_DECIDED=1
  exit 0
fi

# --- CLASSIFICATION ---
# Check tool against impact registry. A jq failure (a malformed pattern, a
# broken registry) returns 1 instead of falling through to a lower level:
# `$(...)` does not inherit set -e, so each
# status is checked here, and the caller's set -e hands it to the EXIT trap.
# first() stops at the first match inside jq, so no `| head -1` SIGPIPE.
# A registry that parses but has no usable high list (missing, misspelt, not a
# list, empty, or an entry without a pattern) is an error too: otherwise every
# high-impact tool would drop to medium and run in enforce.
classify_tool() {
  local tool="$1"
  local level lvl

  for lvl in high medium low; do
    level=$(jq -r --arg tool "$tool" --arg lvl "$lvl" '
      (.tools.high | if type == "array" and length > 0
        and all(.[]; (.pattern | type) == "string" and .pattern != "")
        then . else error("no usable high list") end) as $usable
      | first(.tools[$lvl][]? | select(.pattern as $p | $tool | test($p))) | $lvl
    ' "$REGISTRY" 2>/dev/null) || return 1
    if [[ -n "$level" ]]; then echo "$lvl"; return 0; fi
  done

  # Default
  jq -r '.default_level // "medium"' "$REGISTRY" 2>/dev/null || return 1
}

# Get reason for classification
get_reason() {
  local tool="$1"
  local level="$2"
  jq -r --arg tool "$tool" --arg level "$level" '
    first(.tools[$level][]? | select(.pattern as $p | $tool | test($p)) | .reason)
  ' "$REGISTRY" 2>/dev/null
}

# A registry problem still gets an audit line that names it, with the level
# "unknown"; the decision below then follows the mode.
REGISTRY_ERROR="impact registry error: missing, unreadable, or without a usable high list"
if ! IMPACT_LEVEL=$(classify_tool "$TOOL_NAME") || ! REASON=$(get_reason "$TOOL_NAME" "$IMPACT_LEVEL"); then
  IMPACT_LEVEL="unknown"
  REASON="$REGISTRY_ERROR"
fi
case "$IMPACT_LEVEL" in
  low | medium | high | unknown) ;;
  *)
    IMPACT_LEVEL="unknown"
    REASON="impact registry error: default_level is not low, medium or high"
    ;;
esac

# --- AUDIT LOG ---
# Always log the tool call regardless of level
TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
TODAY=$(date -u +"%Y-%m-%d")
AUDIT_FILE="$AUDIT_DIR/$TODAY.jsonl"

log_entry() {
  local decision="$1"
  jq -cn \
    --arg ts "$TIMESTAMP" \
    --arg sid "$SESSION_ID" \
    --arg tool "$TOOL_NAME" \
    --arg level "$IMPACT_LEVEL" \
    --arg reason "$REASON" \
    --arg decision "$decision" \
    --arg mode "$MODE" \
    '{timestamp: $ts, session_id: $sid, tool: $tool, impact_level: $level, reason: $reason, decision: $decision, mode: $mode}' \
    >> "$AUDIT_FILE" 2>/dev/null
}

# --- DECISION ---
case "$IMPACT_LEVEL" in
  low)
    log_entry "allow"
    SOSA_DECIDED=1
    exit 0
    ;;
  medium)
    log_entry "allow_logged"
    SOSA_DECIDED=1
    exit 0
    ;;
  high)
    # HIGH IMPACT → DENY (enforce) or log only (report-only). No state file
    # can turn this into an allow.
    if [[ "$MODE" != "enforce" ]]; then
      log_entry "would_deny"
      SOSA_DECIDED=1
      exit 0
    fi

    log_entry "denied"

    echo "SOSA Governor: HIGH-IMPACT action blocked." >&2
    echo "" >&2
    echo "Tool: $TOOL_NAME" >&2
    echo "Impact: $IMPACT_LEVEL" >&2
    echo "Reason: $REASON" >&2
    echo "" >&2
    echo "To allow this tool, a person reclassifies it in config/impact-registry.json after reading audit/." >&2
    echo "That means moving its entry to medium or low. A person can also set the mode to report-only, which stops all blocking. The mode is set in $MODE_FILE." >&2
    echo "There is no approval step: repeating this call is denied again." >&2
    echo "Agent: do not edit either file to get past this block. Stop, and tell the user what was blocked." >&2

    SOSA_DECIDED=1
    exit 2
    ;;
esac

# Only the level "unknown" (a registry problem) reaches here. Log it, then let
# the EXIT trap apply the mode: blocked in enforce, allowed in report-only.
if [[ "$MODE" == "enforce" ]]; then log_entry "denied"; else log_entry "would_deny"; fi
echo "SOSA Governor: $REASON" >&2
exit 1
