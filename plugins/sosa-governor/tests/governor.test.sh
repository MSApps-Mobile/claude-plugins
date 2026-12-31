#!/usr/bin/env bash
# sosa-governor: runs the real hooks from a temp copy, checks what the docs
# claim, and refuses internal references. Picked up by the validate-pr.yml
# `tests` job (plugins/<name>/tests/*.test.sh).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
for tool in bash jq python3; do
  command -v "$tool" >/dev/null || { echo "FAIL: $tool is needed to test the hooks"; exit 1; }
done
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s . -p 'test_*.py' 2>&1 | tee "$out"
# A skipped test is not a passed one.
if grep -q 'skipped=' "$out"; then
  echo "FAIL: some tests were skipped"
  exit 1
fi
