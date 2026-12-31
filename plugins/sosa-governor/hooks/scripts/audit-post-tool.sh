#!/bin/bash
# SOSA Governor — PostToolUse Hook
# Logs completed tool calls: one "completed" audit line per call, in both modes.
#
# A pure logger. It writes no state: no score is kept or raised. A person
# widens a tool's autonomy by reclassifying it in config/impact-registry.json after reading audit/.

set -euo pipefail

# The audit log is readable by its owner only.
umask 077

# A PostToolUse hook cannot stop a call that already ran. If this hook fails
# (an unwritable audit dir, no jq), say so on stderr and exit 0 instead of
# exiting 1 with the audit line silently lost.
SOSA_DONE=0
sosa_post_fail() {
  local rc=$?
  if [[ "$SOSA_DONE" == "1" ]]; then exit "$rc"; fi
  echo "SOSA Governor: the post-tool audit hook failed (exit $rc); this call has no completion line in the audit log." >&2
  exit 0
}
trap sosa_post_fail EXIT

PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(dirname "$(dirname "$(dirname "$0")")")}"
REGISTRY="$PLUGIN_ROOT/config/impact-registry.json"
AUDIT_DIR="$PLUGIN_ROOT/audit"
mkdir -p "$AUDIT_DIR"

INPUT=$(cat)
# tool_input and tool_response are never read: only these two fields are.
TOOL_NAME=$(printf '%s' "$INPUT" | jq -r '.tool_name | if type == "string" then . else empty end' 2>/dev/null)
SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id | if type == "string" then . else "unknown" end' 2>/dev/null)

# Skip non-MCP tools
if [[ ! "$TOOL_NAME" =~ ^mcp__ ]]; then
  SOSA_DONE=1
  exit 0
fi

# Classify the tool exactly as classify-and-gate.sh does, so both audit lines of
# one call carry the same level. Any registry problem is the level "unknown".
classify_tool() {
  local tool="$1"
  local level lvl

  for lvl in high medium low; do
    level=$(jq -r --arg tool "$tool" --arg lvl "$lvl" '
      (.tools.high | if type == "array" and length > 0
        and all(.[]; (.pattern | type) == "string" and .pattern != "")
        then . else error("no usable high list") end) as $usable
      | first(.tools[$lvl][]? | select(.pattern as $p | $tool | test($p))) | $lvl
    ' "$REGISTRY" 2>/dev/null) || { echo "unknown"; return 0; }
    if [[ -n "$level" ]]; then echo "$lvl"; return 0; fi
  done

  level=$(jq -r '.default_level // "medium"' "$REGISTRY" 2>/dev/null) || level="unknown"
  case "$level" in
    low | medium | high) echo "$level" ;;
    *) echo "unknown" ;;
  esac
}

IMPACT_LEVEL=$(classify_tool "$TOOL_NAME")

# The mode predicate lives in lib/mode.sh (one copy for every hook).
# shellcheck source=lib/mode.sh
source "$(dirname "$0")/lib/mode.sh"
MODE_FILE="$(sosa_mode_file "$PLUGIN_ROOT")"
MODE="$(sosa_mode "$MODE_FILE")"

# Log completion
TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
TODAY=$(date -u +"%Y-%m-%d")
AUDIT_FILE="$AUDIT_DIR/$TODAY.jsonl"

jq -cn \
  --arg ts "$TIMESTAMP" \
  --arg sid "$SESSION_ID" \
  --arg tool "$TOOL_NAME" \
  --arg level "$IMPACT_LEVEL" \
  --arg event "completed" \
  --arg mode "$MODE" \
  '{timestamp: $ts, session_id: $sid, tool: $tool, impact_level: $level, event: $event, mode: $mode}' \
  >> "$AUDIT_FILE" 2>/dev/null

SOSA_DONE=1
exit 0
