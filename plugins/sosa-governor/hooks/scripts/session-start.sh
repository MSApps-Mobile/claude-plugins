#!/bin/bash
# SOSA Governor — SessionStart Hook
# Outputs governance context so Claude knows SOSA is active.

PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(dirname "$(dirname "$(dirname "$0")")")}"
AUDIT_DIR="$PLUGIN_ROOT/audit"
MODE_FILE="$PLUGIN_ROOT/config/mode.json"
# The mode predicate lives in lib/mode.sh (one copy for every hook).
# shellcheck source=lib/mode.sh
source "$(dirname "$0")/lib/mode.sh"
MODE="$(sosa_mode "$MODE_FILE")"
TODAY=$(date -u +"%Y-%m-%d")
AUDIT_FILE="$AUDIT_DIR/$TODAY.jsonl"

# Count today's actions
TOTAL=0
HIGH=0
DENIED=0
WOULD_DENY=0
if [[ -f "$AUDIT_FILE" ]]; then
  TOTAL=$(wc -l < "$AUDIT_FILE" | tr -d ' ')
  HIGH=$(grep -c '"impact_level":"high"' "$AUDIT_FILE" 2>/dev/null || true)
  DENIED=$(grep -c '"decision":"denied"' "$AUDIT_FILE" 2>/dev/null || true)
  WOULD_DENY=$(grep -c '"decision":"would_deny"' "$AUDIT_FILE" 2>/dev/null || true)
fi

if [[ "$MODE" == "enforce" ]]; then
  HIGH_LINE="- HIGH: blocked (external communication, destructive actions); there is no approval step"
else
  HIGH_LINE="- HIGH: logged as would_deny and allowed (report-only mode never blocks; a hook error lets the call run)"
fi

# A mode value that is neither valid word (for example "Enforce") runs
# report-only, so name it. Display only: $MODE stays the mode.
# jq prints it JSON-quoted on one line, cut to 60 characters; a file with no
# readable value prints nothing.
if [[ "$MODE" != "enforce" ]]; then
  BAD_MODE="$(jq -r '.mode | select(. != null and . != "enforce" and . != "report-only") | tojson | .[0:60]' "$MODE_FILE" 2>/dev/null | head -1)"
  if [[ -n "$BAD_MODE" ]]; then
    echo "WARNING: config/mode.json holds the mode value $BAD_MODE, which is not recognised. The hooks run report-only and block nothing. A person should set it to \"enforce\" or \"report-only\"."
    echo ""
  fi
fi

cat <<EOF
SOSA Governor is active, mode: $MODE. All MCP tool calls are classified by impact level:
- LOW: allowed and logged (read-only operations)
- MEDIUM: allowed and logged (internal writes)
$HIGH_LINE

Today's stats: $TOTAL tool calls, $HIGH high-impact, $DENIED denied, $WOULD_DENY would_deny.

No score widens anything here: a person changes a tool's impact level in config/impact-registry.json after reading the audit log.
Config: ${PLUGIN_ROOT}/config/
EOF

exit 0
