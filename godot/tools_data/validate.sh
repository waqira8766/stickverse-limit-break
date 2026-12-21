#!/usr/bin/env bash
# Convenience wrapper: run the data validator headless and tee the report.
# Usage: godot/tools_data/validate.sh [--fix-dry-run]
# CI note: exits nonzero on any validation failure; W39's workflow can call
# this script directly.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
REPORT="$SCRIPT_DIR/last_report.txt"

GODOT_BIN="${GODOT_BIN:-godot}"
if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
  # Fall back to a local checkout of a Godot binary if present.
  for candidate in "$REPO_ROOT/tools_build"/Godot* "$HOME"/.local/bin/godot*; do
    if [ -x "$candidate" ]; then GODOT_BIN="$candidate"; break; fi
  done
fi

if ! command -v "$GODOT_BIN" >/dev/null 2>&1 && [ ! -x "$GODOT_BIN" ]; then
  echo "ERROR: no Godot binary found. Set GODOT_BIN=/path/to/godot and retry." | tee "$REPORT"
  exit 2
fi

"$GODOT_BIN" --headless --path "$REPO_ROOT/godot" \
  --script res://tools_data/validate.gd -- "$@" 2>&1 | tee "$REPORT"
exit "${PIPESTATUS[0]}"
