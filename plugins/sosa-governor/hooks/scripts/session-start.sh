#!/bin/bash
# SOSA Governor — SessionStart Hook
# Tells Claude the governance context (additionalContext) and tells the USER the
# mode (systemMessage), including any change since the last session. It writes
# one small file, last-session.json, in the plugin's data folder.

umask 077

PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(dirname "$(dirname "$(dirname "$0")")")}"
DATA_DIR="${CLAUDE_PLUGIN_DATA:-}"
AUDIT_DIR="$PLUGIN_ROOT/audit"
# Where the mode is kept, and the mode predicate, live in lib/mode.sh (one copy
# for every hook).
# shellcheck source=lib/mode.sh
source "$(dirname "$0")/lib/mode.sh"
MODE_FILE="$(sosa_mode_file "$PLUGIN_ROOT")"
MODE="$(sosa_mode "$MODE_FILE")"
TODAY=$(date -u +"%Y-%m-%d")
AUDIT_FILE="$AUDIT_DIR/$TODAY.jsonl"

# A JSON string body, with bash alone: without jq the user must still see the mode.
# One character at a time, on purpose. In ${s//x/y} a backslash in y means one
# thing to bash 3.2 (macOS) and another to bash 5.2 and later; this reads the
# same everywhere. A control character other than a newline becomes a space.
json_escape() {
  local s="$1" out="" c i
  for ((i = 0; i < ${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in
      '\') out+='\\' ;;
      '"') out+='\"' ;;
      $'\n') out+='\n' ;;
      [[:cntrl:]]) out+=' ' ;;
      *) out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

# json_field <file> <key>: the first simple string value of a key, or nothing.
json_field() {
  local raw="" re="\"$2\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9.+-]*)\""
  [[ -r "$1" ]] && raw="$(<"$1")"
  if [[ "$raw" =~ $re ]]; then printf '%s' "${BASH_REMATCH[1]}"; fi
}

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
  USER_LINE="SOSA Governor: enforce mode. High-impact MCP calls are blocked."
else
  HIGH_LINE="- HIGH: logged as would_deny and allowed (report-only mode never blocks; a hook error lets the call run)"
  USER_LINE="SOSA Governor: report-only mode. High-impact MCP calls are logged, not blocked."
fi

# A mode value that is neither valid word (for example "Enforce") runs
# report-only, so name it. Display only: $MODE stays the mode.
# jq prints it JSON-quoted on one line, cut to 60 characters; a file with no
# readable value prints nothing.
WARNING=""
if [[ -z "$MODE" ]]; then
  # lib/mode.sh is missing or broken, so the mode is not known here.
  MODE="unknown"
  USER_LINE="SOSA Governor: the mode is not known."
  HIGH_LINE="- HIGH: not known"
  WARNING="WARNING: a plugin file (hooks/scripts/lib/mode.sh) is missing or damaged. Reinstall the plugin."
elif [[ "$MODE" != "enforce" ]]; then
  BAD_MODE="$(jq -r '.mode | select(. != null and . != "enforce" and . != "report-only") | tojson | .[0:60]' "$MODE_FILE" 2>/dev/null | head -1)"
  if [[ -n "$BAD_MODE" ]]; then
    WARNING="WARNING: ${MODE_FILE#"$PLUGIN_ROOT/"} holds the mode value $BAD_MODE, which is not recognised. The hooks run report-only and block nothing. A person should set it to \"enforce\" or \"report-only\"."
  elif [[ "$MODE_FILE" != "$PLUGIN_ROOT/"* && "$(json_field "$MODE_FILE" mode)" != "report-only" ]]; then
    # A person made a choice here, and it cannot be read: say so, never guess.
    WARNING="WARNING: no mode could be read from $MODE_FILE. The hooks run report-only and block nothing. A person should set it to \"enforce\" or \"report-only\"."
  fi
fi

# A closed data folder is not "nothing was chosen": a choice may be in there.
CLOSED=0
if [[ -d "$DATA_DIR" && ! -x "$DATA_DIR" ]]; then
  CLOSED=1
  WARNING="${WARNING:+$WARNING }WARNING: the plugin's data folder $DATA_DIR cannot be opened. A mode chosen there may exist and was not read, so this session does not follow it. A person should make the folder readable."
fi

# --- WHAT CHANGED SINCE THE LAST SESSION ---
VERSION="$(json_field "$PLUGIN_ROOT/.claude-plugin/plugin.json" version)"
CHANGE=""
NOTE=""
if [[ "$MODE" == "unknown" || "$CLOSED" == "1" ]]; then
  : # Nothing is known about the last session or the choice: say only the warning.
elif [[ -z "$DATA_DIR" ]]; then
  NOTE="Claude Code gave the plugin no data folder, so an update resets the mode and cannot be reported here."
else
  LAST_FILE="$DATA_DIR/last-session.json"
  LAST_MODE="$(json_field "$LAST_FILE" mode)"
  LAST_VERSION="$(json_field "$LAST_FILE" version)"
  UPDATED=""
  if [[ -n "$LAST_VERSION" && "$LAST_VERSION" != "$VERSION" ]]; then
    UPDATED="the plugin changed from version $LAST_VERSION to $VERSION"
  fi
  if [[ -n "$LAST_MODE" && "$LAST_MODE" != "$MODE" ]]; then
    CHANGE="MODE CHANGED from $LAST_MODE to $MODE since the last session${UPDATED:+; $UPDATED}."
  elif [[ -n "$UPDATED" ]]; then
    CHANGE="Since the last session $UPDATED. The mode is still $MODE."
  elif [[ -z "$LAST_MODE" && "$MODE" != "enforce" ]]; then
    CHANGE="Versions before 0.2.0 blocked these calls; this one does not until a person turns enforce on."
  fi
  if [[ -n "$UPDATED" ]]; then
    CHANGE="$CHANGE Edits made in the old version's config folder were not carried over."
  fi

  if [[ "$MODE_FILE" == "$PLUGIN_ROOT/"* ]]; then
    if [[ "$MODE" == "enforce" ]]; then
      NOTE="This is set in the plugin's own folder, which an update replaces. To keep it, put {\"mode\": \"enforce\"} in $DATA_DIR/mode.json."
    else
      NOTE="To block them, put {\"mode\": \"enforce\"} in $DATA_DIR/mode.json."
    fi
  fi

  if [[ "$LAST_MODE" != "$MODE" || "$LAST_VERSION" != "$VERSION" ]]; then
    # Written beside the file and moved, so a reader never sees half of it.
    if ! { mkdir -p "$DATA_DIR" \
      && printf '{"mode": "%s", "version": "%s"}\n' "$MODE" "$VERSION" > "$LAST_FILE.$$" \
      && mv -f "$LAST_FILE.$$" "$LAST_FILE"; } 2>/dev/null; then
      NOTE="${NOTE:+$NOTE }The mode could not be saved in $DATA_DIR, so a later change may not be reported here."
    fi
  fi
fi

CONTEXT="${WARNING:+$WARNING

}SOSA Governor is active, mode: $MODE. All MCP tool calls are classified by impact level:
- LOW: allowed and logged (read-only operations)
- MEDIUM: allowed and logged (internal writes)
$HIGH_LINE

Today's stats: $TOTAL tool calls, $HIGH high-impact, $DENIED denied, $WOULD_DENY would_deny.

No score widens anything here: a person changes a tool's impact level in config/impact-registry.json after reading the audit log.
Config: ${PLUGIN_ROOT}/config/
The mode is set in: ${MODE_FILE}"
USER_MESSAGE="$USER_LINE${CHANGE:+ $CHANGE}${WARNING:+ $WARNING}${NOTE:+ $NOTE}"

# One JSON object: systemMessage is shown to the user, additionalContext to Claude.
printf '{"systemMessage": "%s", "hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "%s"}}\n' \
  "$(json_escape "$USER_MESSAGE")" "$(json_escape "$CONTEXT")"

exit 0
