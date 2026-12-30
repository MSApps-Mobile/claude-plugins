#!/usr/bin/env bash
# opsagent-shopify mcp-server: lockfile install, typecheck, unit tests (no network).
# Picked up by the validate-pr.yml `tests` job (plugins/<name>/tests/*.test.sh).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../mcp-server"
npm ci --no-audit --no-fund
npx tsc --noEmit
npx vitest run --maxWorkers=3
