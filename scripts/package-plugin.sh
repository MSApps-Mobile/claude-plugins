#!/bin/bash
# ╔═══════════════════════════════════════════════════╗
# ║  package-plugin.sh                                ║
# ║  Packages a whole plugins/<name>/ tree into a     ║
# ║  distributable .plugin zip file                   ║
# ╚════════════════════════════════════════════════════╝
#
# Usage: ./scripts/package-plugin.sh <plugin-name> [output-dir]
#
# Input:  plugins/{name}/ (must contain .claude-plugin/plugin.json)
# Output: {output-dir}/{name}-{version}.plugin
#
# The .plugin format is a zip archive of the whole plugin directory.
# The root of the zip IS the plugin directory contents, i.e.
# .claude-plugin/plugin.json, skills/, hooks/, ... (not nested under
# another folder).

set -euo pipefail

PLUGIN_NAME="${1:?Usage: package-plugin.sh <plugin-name> [output-dir]}"
OUTPUT_DIR="${2:-dist}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Card 7uYEVnlQ: the plugin name is a folder name from merged repo content and
# release.yml runs this under contents: write. Refuse any name outside
# ^[a-z0-9][a-z0-9-]*$ (the same guard bump-version.sh runs), and pass the name and
# path to Python only as argv, never inside its source.
bash "$SCRIPT_DIR/check-plugin-name.sh" "$PLUGIN_NAME"
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
PLUGIN_DIR="$REPO_ROOT/plugins/$PLUGIN_NAME"
CLAUDE_PLUGIN_DIR="$PLUGIN_DIR/.claude-plugin"

# Card qn7w3OsR: every value printed below (paths built from the checkout path
# and the output directory) goes through gha_escape, so a newline in it cannot
# start a workflow-command line of its own in the release log.
source "$(dirname "${BASH_SOURCE[0]}")/gha-escape.sh"

# ── Validation ──────────────────────────────────────
if [[ ! -d "$PLUGIN_DIR" ]]; then
  echo "::error::$(gha_escape "Plugin directory not found: $PLUGIN_DIR")"
  exit 1
fi

if [[ ! -d "$CLAUDE_PLUGIN_DIR" ]]; then
  echo "::error::$(gha_escape "Missing .claude-plugin/ directory in $PLUGIN_DIR")"
  exit 1
fi

if [[ ! -f "$CLAUDE_PLUGIN_DIR/plugin.json" ]]; then
  echo "::error::$(gha_escape "Missing plugin.json in $CLAUDE_PLUGIN_DIR")"
  exit 1
fi

# ── Read version from plugin.json ───────────────────
VERSION=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$CLAUDE_PLUGIN_DIR/plugin.json" 2>/dev/null)
if [[ -z "$VERSION" ]]; then
  echo "::error::Could not read version from plugin.json"
  exit 1
fi

# mkdir, rm, zip, unzip and du print their own error text, which can carry the
# checkout path or the output path. Capture it and print it through gha_escape,
# never raw.
TOOL_ERR="$(mktemp)"
trap 'rm -f "$TOOL_ERR"' EXIT

# tool_failed <tool>: print the tool's captured error text as one escaped
# ::error:: line and stop.
tool_failed() {
  echo "::error::$(gha_escape "$1 failed: $(cat "$TOOL_ERR")")"
  exit 1
}

# ── Prepare output dir ──────────────────────────────
mkdir -p "$OUTPUT_DIR" 2>"$TOOL_ERR" || tool_failed mkdir
OUTPUT_FILE="$OUTPUT_DIR/$PLUGIN_NAME-$VERSION.plugin"

# Remove any existing build for this version
rm -f "$OUTPUT_FILE" 2>"$TOOL_ERR" || tool_failed rm

# ── Create the zip ──────────────────────────────────
# We zip the CONTENTS of the plugin dir so the archive root holds
# .claude-plugin/, skills/, hooks/, etc. Zipping only .claude-plugin/
# shipped an archive with just plugin.json (card 2cbdYCv2).
#
# OUTPUT_FILE can be absolute (CI passes /tmp/dist-test/...) or
# relative (the default "dist"). Once we `cd` into the plugin dir
# the relative path resolves incorrectly, and prefixing with $OLDPWD
# breaks for absolute paths (zip sees /pwd//tmp/...). Resolve once,
# up front, and pass the absolute path to zip.
if [[ "$OUTPUT_FILE" = /* ]]; then
  ZIP_TARGET="$OUTPUT_FILE"
else
  ZIP_TARGET="$PWD/$OUTPUT_FILE"
fi

cd "$PLUGIN_DIR"
zip -r -q "$ZIP_TARGET" . \
  --exclude "*.DS_Store" \
  --exclude "*/__pycache__/*" \
  --exclude "__pycache__/*" \
  --exclude "*.pyc" \
  --exclude "*/node_modules/*" \
  --exclude "node_modules/*" \
  --exclude ".git/*" >"$TOOL_ERR" 2>&1 || tool_failed zip
# zip can warn and still succeed; print any warning escaped.
if [[ -s "$TOOL_ERR" ]]; then
  gha_escape "zip: $(cat "$TOOL_ERR")"; echo
fi
cd "$OLDPWD"

# ── Verify ──────────────────────────────────────────
if [[ ! -f "$OUTPUT_FILE" ]]; then
  echo "::error::$(gha_escape "Package creation failed — file not found: $OUTPUT_FILE")"
  exit 1
fi

# Guard: a zip holding <= 1 file is an empty shell (card 2cbdYCv2).
LISTING=$(unzip -Z1 "$OUTPUT_FILE" 2>"$TOOL_ERR") || tool_failed unzip
ENTRIES=$(printf '%s\n' "$LISTING" | grep -vc '/$' || true)
if [[ "$ENTRIES" -le 1 ]]; then
  echo "::error::$(gha_escape "Packaged zip $OUTPUT_FILE has only $ENTRIES file entries (<= 1) - refusing to ship an empty package")"
  exit 1
fi
echo "Zip holds $ENTRIES files"

DU_OUT=$(du -sh "$OUTPUT_FILE" 2>"$TOOL_ERR") || tool_failed du
SIZE="${DU_OUT%%$'\t'*}"
gha_escape "✓ Packaged $PLUGIN_NAME v$VERSION → $OUTPUT_FILE ($SIZE)"; echo

# Output for GitHub Actions step chaining. gha_set_outputs refuses a value
# with CR or LF (a newline in the output directory or the plugin.json version
# would add an output key of its own) and then writes neither key.
gha_set_outputs plugin_file "$OUTPUT_FILE" plugin_version "$VERSION" || exit 1
