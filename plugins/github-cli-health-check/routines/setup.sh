#!/usr/bin/env bash
# Cloud-environment setup script for the GitHub CLI health check Routine.
# Runs once per cloud environment build (result is cached).
#
# Purpose: check that `gh` is already on PATH and that a GitHub token is
# present in the environment. This script only reads: it downloads nothing,
# installs nothing, and writes no file (no shell profile, no PATH change).
#
# Installing `gh` is the user's own step. See routines/README.md,
# "Install gh in the environment (your step)".
set -euo pipefail

echo "[setup] GitHub CLI health check Routine — environment check"
echo "[setup] date:   $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "[setup] uname:  $(uname -a)"

# --- 1. gh must already be installed ------------------------------------------
if ! command -v gh >/dev/null 2>&1; then
  {
    echo "[setup] ERROR: gh (GitHub CLI) is not on PATH."
    echo "[setup] This script does not install software. Install gh yourself,"
    echo "[setup] from the official instructions, then run this script again:"
    echo "[setup]   https://github.com/cli/cli#installation"
    echo "[setup]   Linux: https://github.com/cli/cli/blob/trunk/docs/install_linux.md"
  } >&2
  exit 1
fi
echo "[setup] gh present: $(gh --version | head -n1)"

# --- 2. Authentication ---------------------------------------------------------
# The Claude Code cloud runtime exposes the user's GitHub token as GITHUB_TOKEN.
# gh reads GH_TOKEN and then GITHUB_TOKEN by itself, so nothing is re-exported
# and nothing is persisted.
if [[ -n "${GH_TOKEN:-}" || -n "${GITHUB_TOKEN:-}" ]]; then
  if gh auth status 2>&1 | grep -qE 'Logged in|active account'; then
    echo "[setup] auth: OK"
  else
    echo "[setup] auth: not logged in (token present but gh rejected it)" >&2
  fi
else
  echo "[setup] auth: no GITHUB_TOKEN / GH_TOKEN in environment" >&2
fi

echo "[setup] done"
