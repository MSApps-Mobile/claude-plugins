#!/usr/bin/env bash
# Cloud-environment setup script for the GitHub CLI health check Routine.
# Runs once per cloud environment build (result is cached).
#
# Purpose: check that `gh` is already on PATH and runs. This script only
# reads: it downloads nothing, installs nothing, and writes no file (no shell
# profile, no PATH change).
#
# Installing `gh` is the user's own step. See routines/README.md,
# "Install gh in the environment (your step)".
set -euo pipefail

echo "[setup] GitHub CLI health check Routine — environment check"
echo "[setup] date:   $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "[setup] uname:  $(uname -a)"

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
# On PATH is not enough: a broken binary must stop the setup too. The version is
# read on its own line because a failure inside `echo "$(...)"` does not stop the
# script, even with `set -e`.
if ! GH_VERSION_TEXT=$(gh --version) || [[ -z "$GH_VERSION_TEXT" ]]; then
  echo "[setup] ERROR: gh is on PATH ($(command -v gh)) but 'gh --version' failed or printed nothing. Reinstall gh." >&2
  exit 1
fi
echo "[setup] gh present: ${GH_VERSION_TEXT%%$'\n'*}"

# Authentication is not checked here. The token arrives when the Routine runs, not
# when the environment is built, so routines/prompt.md checks it at run time.
echo "[setup] done"
