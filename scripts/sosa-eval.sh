#!/bin/bash
# ╔══════════════════════════════════════════════════╗
# ║  SOSA™ Evaluation — Automated Compliance Scorer  ║
# ║  Scores every plugin, skill, and scheduled task   ║
# ║  against the four SOSA pillars (S/O/S/A)          ║
# ╚══════════════════════════════════════════════════╝
#
# Usage: ./scripts/sosa-eval.sh [repo-root] [--json] [--ci]
#   --json   Output machine-readable JSON report
#   --ci     Exit 1 if any item is below Level 1 (70%)
#
# SEC1 scores a pattern search for hardcoded secrets. It is not a pre-commit
# secret scanner and does not replace one.
#
set -euo pipefail

REPO_ROOT="${1:-.}"
JSON_MODE=false
CI_MODE=false
for arg in "$@"; do
  [[ "$arg" == "--json" ]] && JSON_MODE=true
  [[ "$arg" == "--ci" ]] && CI_MODE=true
done

# ── Score accumulators ──
declare -a RESULTS_NAME=()
declare -a RESULTS_TYPE=()
declare -a RESULTS_S=()
declare -a RESULTS_O=()
declare -a RESULTS_SEC=()
declare -a RESULTS_A=()
declare -a RESULTS_TOTAL=()
declare -a RESULTS_LEVEL=()
declare -a RESULTS_ISSUES=()
BELOW_LEVEL1=0

# The files under directory $1 that are part of the repo, written to file $2 as
# NUL-separated paths relative to $1. In a git work tree that is what git tracks
# there: a dependency someone committed (node_modules included) is listed and
# scored like any other file, while a local, untracked `npm install` is not part
# of the repo and cannot change a score. Outside a work tree every file under $1
# is listed. Returns 0 only when the listing is complete, so callers fail closed.
tracked_files() {
  local d="${1%/}" out="$2" raw f
  if [ "$(git -C "$d" rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    raw="$(mktemp)" || return 1
    if ! git -C "$d" ls-files -z -- . > "$raw"; then
      rm -f "$raw"
      return 1
    fi
    if ! : > "$out"; then
      rm -f "$raw"
      return 1
    fi
    # -L keeps a tracked symlink whose target is missing: it is still committed.
    # Every append is checked (set -e is off under the caller's ||), so a
    # failed write never passes for a complete listing.
    while IFS= read -r -d '' f; do
      if [ -e "$d/$f" ] || [ -L "$d/$f" ]; then
        printf '%s\0' "$f" >> "$out" || { rm -f "$raw"; return 1; }
      fi
    done < "$raw" || { rm -f "$raw"; return 1; }
    rm -f "$raw"
  else
    ( cd "$d" && find . \( -type f -o -type l \) -print0 ) > "$out" || return 1
  fi
  return 0
}

eval_item() {
  local dir="$1" name="$2" type="$3"
  local s_score=0 s_max=0
  local o_score=0 o_max=0
  local sec_score=0 sec_max=0
  local a_score=0 a_max=0
  local issues=""

  # The item's files, listed once (see tracked_files). A check that reads the
  # listing awards nothing when it did not complete.
  local listing listed=true
  listing="$(mktemp)"
  tracked_files "$dir" "$listing" || listed=false

  # ════════════════════════════════════
  # PILLAR 1: SUPERVISED (max 5 points)
  # ════════════════════════════════════
  s_max=5

  # S1: Has SKILL.md with role spec (2 pts)
  local skill_found=false
  while IFS= read -r sf; do
    skill_found=true
    if grep -qi "trigger\|when to use\|use this skill\|description" "$sf" 2>/dev/null; then
      ((s_score+=2))
    else
      ((s_score+=1))
      issues="$issues|S: SKILL.md missing trigger/role spec"
    fi
    break  # score first SKILL.md only
  done < <(find "$dir" \( -name node_modules -o -name .git \) -prune -o -name "SKILL.md" -print 2>/dev/null)
  if [ "$skill_found" = false ]; then
    issues="$issues|S: No SKILL.md found"
  fi

  # S2: Impact level declared (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "impact.*level\|impact.*:.*\(low\|medium\|high\)" "$dir" --include="*.md" --include="*.json" 2>/dev/null; then
    ((s_score+=1))
  else
    issues="$issues|S: No impact level declared"
  fi

  # S3: Human approval gates for high-impact (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "confirm\|approval\|human.*review\|ask.*user\|permission" "$dir" --include="*.md" 2>/dev/null; then
    ((s_score+=1))
  else
    issues="$issues|S: No approval/confirmation gates found"
  fi

  # S4: Escalation path defined (1 pt)  
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "escalat\|fallback\|error.*handling\|fail.*safe" "$dir" --include="*.md" 2>/dev/null; then
    ((s_score+=1))
  fi

  # ════════════════════════════════════
  # PILLAR 2: ORCHESTRATED (max 5 pts)
  # ════════════════════════════════════
  o_max=5

  # O1: Dependency manifest (1 pt)
  if [ -f "$dir/.mcp.json" ] || [ -f "$dir/.claude-plugin/plugin.json" ] || find "$dir" \( -name node_modules -o -name .git \) -prune -o -name "plugin.json" -path "*/.claude-plugin/*" -print 2>/dev/null | grep -q .; then
    ((o_score+=1))
  else
    issues="$issues|O: No dependency manifest (.mcp.json or plugin.json)"
  fi

  # O2: Token efficiency — every SKILL.md in the repo under 2000 words (1 pt).
  # Fail closed: a listing or a word count that did not complete is not lean.
  local lean=true sf wc
  if ! $listed; then
    lean=false
    issues="$issues|O: could not list files to measure SKILL.md size"
  else
    while IFS= read -r -d '' sf; do
      sf="${sf#./}"
      [ "${sf##*/}" = "SKILL.md" ] || continue
      if ! wc=$(wc -w < "${dir%/}/$sf" | tr -d ' ') || [ -z "$wc" ]; then
        lean=false
        issues="$issues|O: could not measure $sf"
        continue
      fi
      if [ "$wc" -gt 2000 ]; then
        lean=false
        issues="$issues|O: SKILL.md is $wc words (target <2000)"
      fi
    done < "$listing"
  fi
  if $lean; then ((o_score+=1)); fi

  # O3: Plan-Act-Verify loop (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "plan.*phase\|act.*phase\|verify.*phase\|plan.*act.*verify\|step.*1.*step.*2\|## Plan\|## Act\|## Verify\|workflow\|procedure" "$dir" --include="*.md" 2>/dev/null; then
    ((o_score+=1))
  else
    issues="$issues|O: No Plan-Act-Verify structure found"
  fi

  # O4: Structured outputs (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "json\|structured.*output\|report\|summary.*format\|markdown" "$dir" --include="*.md" 2>/dev/null; then
    ((o_score+=1))
  fi

  # O5: No duplicate/redundant components (1 pt — always pass unless detected)
  ((o_score+=1))

  # ════════════════════════════════════
  # PILLAR 3: SECURED (max 5 points)
  # ════════════════════════════════════
  sec_max=5

  # SEC1: No hardcoded secrets (2 pts — critical). Every file under the item is
  # searched, node_modules included, and a hit counts when the file is part of
  # the repo (see tracked_files): a committed dependency's secret is flagged, a
  # local untracked install's is not. Fail closed: a grep status other than 0
  # or 1, or a listing that did not complete, never awards the points.
  local sec1_hits sec1_rc=0 sec1_found=false hit t
  sec1_hits="$(mktemp)"
  ( cd "$dir" || exit 2
    grep -rl --null "api_key\s*=\s*['\"].\+['\"]\\|password\s*=\s*['\"].\+['\"]\\|token\s*=\s*['\"].\{20,\}['\"]" . --include="*.md" --include="*.json" --include="*.ts" --include="*.js" --include="*.py"
  ) > "$sec1_hits" || sec1_rc=$?
  if [ "$sec1_rc" -eq 0 ] && $listed; then
    while IFS= read -r -d '' hit; do
      hit="${hit#./}"
      while IFS= read -r -d '' t; do
        if [ "${t#./}" = "$hit" ]; then sec1_found=true; break; fi
      done < "$listing"
      if $sec1_found; then break; fi
    done < "$sec1_hits"
  fi
  rm -f "$sec1_hits"
  if ! $listed; then
    issues="$issues|SEC: secrets scan did not complete (file listing failed)"
  elif [ "$sec1_rc" -gt 1 ]; then
    issues="$issues|SEC: secrets scan did not complete (grep status $sec1_rc)"
  elif $sec1_found; then
    issues="$issues|SEC: HARDCODED SECRETS DETECTED"
  else
    ((sec_score+=2))
  fi

  # SEC2: No .env files (1 pt). Every file in the repo counts, a committed
  # node_modules/**/.env included (see tracked_files). Fail closed: the point is
  # awarded only when the listing completed and holds no .env file.
  local env_found=false env_f
  if $listed; then
    while IFS= read -r -d '' env_f; do
      case "${env_f##*/}" in
        .env|.env.*) env_found=true; break ;;
      esac
    done < "$listing"
  fi
  if ! $listed; then
    issues="$issues|SEC: could not list files for the .env check"
  elif $env_found; then
    issues="$issues|SEC: .env files committed"
  else
    ((sec_score+=1))
  fi

  # SEC3: Credential reference to config/env vars (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "env.*var\|config.*file\|~/.config\|environment\|credential.*store\|keyring\|secret.*manag" "$dir" --include="*.md" 2>/dev/null; then
    ((sec_score+=1))
  fi

  # SEC4: Prompt injection awareness (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "inject\|sanitiz\|validat\|untrusted\|malicious" "$dir" --include="*.md" 2>/dev/null; then
    ((sec_score+=1))
  fi

  # ════════════════════════════════════
  # PILLAR 4: AGENTS — RTMP (max 5 pts)
  # ════════════════════════════════════
  a_max=5

  # A1: Role spec — R (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "role\|purpose\|objective\|responsible\|boundaries" "$dir" --include="*.md" 2>/dev/null; then
    ((a_score+=1))
  else
    issues="$issues|A: No role specification"
  fi

  # A2: Tool manifest — T (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "tool\|mcp\|api\|connector\|integration" "$dir" --include="*.md" --include="*.json" 2>/dev/null; then
    ((a_score+=1))
  fi

  # A3: Memory — M (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "memory\|persist\|state\|store\|notion\|calendar\|database\|history" "$dir" --include="*.md" 2>/dev/null; then
    ((a_score+=1))
  fi

  # A4: Planning policy — P (1 pt)
  if grep -rqi --exclude-dir=node_modules --exclude-dir=.git "step\|workflow\|procedure\|sequence\|precondition\|postcondition\|instruction" "$dir" --include="*.md" 2>/dev/null; then
    ((a_score+=1))
  fi

  # A5: Documentation (CLAUDE.md or README) (1 pt)
  if [ -f "$dir/CLAUDE.md" ] || [ -f "$dir/README.md" ]; then
    ((a_score+=1))
  else
    issues="$issues|A: No CLAUDE.md or README.md"
  fi

  rm -f "$listing"

  # ── Calculate total ──
  local total_score=$((s_score + o_score + sec_score + a_score))
  local total_max=$((s_max + o_max + sec_max + a_max))
  local pct=$((total_score * 100 / total_max))
  local level="None"
  if [ "$pct" -ge 100 ]; then level="Level 3"
  elif [ "$pct" -ge 85 ]; then level="Level 2"
  elif [ "$pct" -ge 70 ]; then level="Level 1"
  else
    level="Below L1"
    ((++BELOW_LEVEL1))
  fi

  RESULTS_NAME+=("$name")
  RESULTS_TYPE+=("$type")
  RESULTS_S+=("$s_score/$s_max")
  RESULTS_O+=("$o_score/$o_max")
  RESULTS_SEC+=("$sec_score/$sec_max")
  RESULTS_A+=("$a_score/$a_max")
  RESULTS_TOTAL+=("$total_score/$total_max ($pct%)")
  RESULTS_LEVEL+=("$level")
  RESULTS_ISSUES+=("${issues#|}")
}

# ── Run evaluations ──

# Plugins
for d in "$REPO_ROOT"/plugins/*/; do
  [ -d "$d" ] && eval_item "$d" "$(basename "$d")" "plugin"
done

# Skills
for d in "$REPO_ROOT"/skills/*/; do
  [ -d "$d" ] && [ "$(basename "$d")" != "standalone" ] && eval_item "$d" "$(basename "$d")" "skill"
done

# Scheduled tasks (sample first 10 for speed)
count=0
for d in "$REPO_ROOT"/scheduled-tasks/*/; do
  [ -d "$d" ] && eval_item "$d" "$(basename "$d")" "task"
  ((++count))
  [ "$count" -ge 53 ] && break
done

# Agents
for d in "$REPO_ROOT"/agents/*/; do
  [ -d "$d" ] && eval_item "$d" "$(basename "$d")" "agent"
done

# ── Output ──
N=${#RESULTS_NAME[@]}

if $JSON_MODE; then
  echo "["
  for ((i=0; i<N; i++)); do
    [ "$i" -gt 0 ] && echo ","
    issues_json=$(echo "${RESULTS_ISSUES[$i]}" | sed 's/|/","/g')
    [ -n "$issues_json" ] && issues_json="\"$issues_json\"" || issues_json=""
    cat << JEOF
  {
    "name": "${RESULTS_NAME[$i]}",
    "type": "${RESULTS_TYPE[$i]}",
    "supervised": "${RESULTS_S[$i]}",
    "orchestrated": "${RESULTS_O[$i]}",
    "secured": "${RESULTS_SEC[$i]}",
    "agents": "${RESULTS_A[$i]}",
    "total": "${RESULTS_TOTAL[$i]}",
    "level": "${RESULTS_LEVEL[$i]}",
    "issues": [$issues_json]
  }
JEOF
  done
  echo "]"
else
  echo ""
  echo "╔══════════════════════════════════════════════════════════════╗"
  echo "║          SOSA™ Evaluation Report — $(date +%Y-%m-%d)            ║"
  echo "╚══════════════════════════════════════════════════════════════╝"
  echo ""
  printf "%-30s %-8s  %-5s %-5s %-5s %-5s  %-14s  %s\n" "Name" "Type" "S" "O" "Sec" "A" "Total" "Level"
  printf "%-30s %-8s  %-5s %-5s %-5s %-5s  %-14s  %s\n" "────────────────────────────" "──────" "───" "───" "───" "───" "────────────" "───────"
  for ((i=0; i<N; i++)); do
    printf "%-30s %-8s  %-5s %-5s %-5s %-5s  %-14s  %s\n" \
      "${RESULTS_NAME[$i]}" "${RESULTS_TYPE[$i]}" \
      "${RESULTS_S[$i]}" "${RESULTS_O[$i]}" "${RESULTS_SEC[$i]}" "${RESULTS_A[$i]}" \
      "${RESULTS_TOTAL[$i]}" "${RESULTS_LEVEL[$i]}"
  done

  # Summary stats
  local_l3=0 local_l2=0 local_l1=0 local_below=0
  for ((i=0; i<N; i++)); do
    case "${RESULTS_LEVEL[$i]}" in
      "Level 3") ((++local_l3)) ;;
      "Level 2") ((++local_l2)) ;;
      "Level 1") ((++local_l1)) ;;
      *) ((++local_below)) ;;
    esac
  done

  echo ""
  echo "── Summary ──"
  echo "Total items evaluated: $N"
  echo "Level 3 (Full):     $local_l3"
  echo "Level 2 (Standard): $local_l2"
  echo "Level 1 (Basic):    $local_l1"
  echo "Below Level 1:      $local_below"
  echo ""

  # Show issues for items below Level 2
  has_issues=false
  for ((i=0; i<N; i++)); do
    if [ -n "${RESULTS_ISSUES[$i]}" ]; then
      if ! $has_issues; then
        echo "── Issues Requiring Attention ──"
        has_issues=true
      fi
      echo ""
      echo "  ${RESULTS_NAME[$i]} (${RESULTS_LEVEL[$i]}):"
      IFS='|' read -ra ISS <<< "${RESULTS_ISSUES[$i]}"
      for issue in "${ISS[@]}"; do
        echo "    • $issue"
      done
    fi
  done
  echo ""
fi

if $CI_MODE && [ "$BELOW_LEVEL1" -gt 0 ]; then
  echo "SOSA eval FAILED: $BELOW_LEVEL1 items below Level 1"
  exit 1
fi
