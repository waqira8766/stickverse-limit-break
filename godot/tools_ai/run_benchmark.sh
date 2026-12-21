#!/usr/bin/env bash
# run_benchmark.sh — headless AI-vs-AI regression benchmark.
# Ownership: godot/tools_ai/run_benchmark.sh
#
#   ./tools_ai/run_benchmark.sh quick   # 5 starters, 10 pairs, standard+ace (default)
#   ./tools_ai/run_benchmark.sh full    # whole roster, all ordered pairs
#   MODE=full ./tools_ai/run_benchmark.sh
#
# Godot binary resolution order: $GODOT_BIN, /tmp/godot-bin/godot (CI cache),
# the local /tmp/opencode download, then PATH.
#
# Exit codes mirror ai_benchmark.gd: 0 = PASS or SKIPPED, 1 = FAIL (gate).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

MODE="${1:-quick}"
case "$MODE" in
  quick|full) shift || true ;;
  *) echo "usage: run_benchmark.sh [quick|full] [extra ai_benchmark.gd args]" >&2; exit 2 ;;
esac

GODOT_BIN="${GODOT_BIN:-}"
if [ -z "$GODOT_BIN" ]; then
  for candidate in /tmp/godot-bin/godot /tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64; do
    if [ -x "$candidate" ]; then GODOT_BIN="$candidate"; break; fi
  done
fi
if [ -z "$GODOT_BIN" ]; then
  GODOT_BIN="$(command -v godot || true)"
fi
if [ -z "$GODOT_BIN" ] || [ ! -x "$GODOT_BIN" ]; then
  echo "run_benchmark.sh: no Godot binary found (set GODOT_BIN=/path/to/godot)" >&2
  exit 2
fi

echo "godot   : $GODOT_BIN ($("$GODOT_BIN" --version 2>/dev/null || echo 'version probe failed'))"
echo "project : $GODOT_ROOT"
echo "mode    : $MODE"

# Import once so the global class cache (class_name registry) is fresh; a
# stale cache would make the benchmark's ClassDB guard report a false skip.
"$GODOT_BIN" --headless --path "$GODOT_ROOT" --import >/dev/null 2>&1 || true

exec "$GODOT_BIN" --headless --path "$GODOT_ROOT" \
  -s res://tools_ai/ai_benchmark.gd -- "--$MODE" "$@"
