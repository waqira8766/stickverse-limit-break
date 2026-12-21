#!/usr/bin/env bash
# run_checks.sh — evidence/QA gate for the Godot rebuild.
# 1) --headless --import (capture error count)
# 2) --headless -s tests/run_tests.gd
# 3) every godot/tests/*_test.gd that is a SceneTree script
# Exit nonzero if anything failed, but ALWAYS print the full tail of output.
# Concurrent workers may leave parse errors; those are reported, not fatal here.
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=$(mktemp -d /tmp/opencode/run_checks.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
cd "$REPO_DIR"

FAIL=0
echo "=== [1/3] import ==="
xvfb-run -a "$GODOT" --headless --path "$REPO_DIR" --import > "$WORK/import.log" 2>&1
IMPORT_RC=$?
IMPORT_ERRORS=$(grep -ciE "SCRIPT ERROR|Parse Error|ERROR:" "$WORK/import.log" || true)
echo "import rc=$IMPORT_RC, error_lines=$IMPORT_ERRORS"
grep -iE "SCRIPT ERROR|Parse Error|ERROR:" "$WORK/import.log" | head -40
[ $IMPORT_RC -eq 0 ] || FAIL=1

echo "=== [2/3] run_tests.gd ==="
"$GODOT" --headless --path "$REPO_DIR" -s tests/run_tests.gd > "$WORK/run_tests.log" 2>&1
T_RC=$?
tail -25 "$WORK/run_tests.log"
grep -E "RESULT:" "$WORK/run_tests.log" || true
[ $T_RC -eq 0 ] || FAIL=1

echo "=== [3/3] tests/*_test.gd (SceneTree scripts) ==="
SUMMARY="$WORK/summary.txt"
: > "$SUMMARY"
shopt -s nullglob
for t in "$REPO_DIR"/tests/*_test.gd; do
  # Only run SceneTree scripts; plain class scripts cannot run with -s.
  if ! head -1 "$t" | grep -q "extends SceneTree"; then
    echo "SKIP $(basename "$t") (not a SceneTree script)" | tee -a "$SUMMARY"
    continue
  fi
  OUT="$WORK/$(basename "$t").log"
  timeout 120 "$GODOT" --headless --path "$REPO_DIR" -s "tests/$(basename "$t")" > "$OUT" 2>&1
  RC=$?
  if [ $RC -eq 0 ] && ! grep -qiE "SCRIPT ERROR|Parse Error" "$OUT"; then
    echo "PASS $(basename "$t")" | tee -a "$SUMMARY"
  else
    echo "FAIL $(basename "$t") rc=$RC" | tee -a "$SUMMARY"
    FAIL=1
  fi
  grep -E "RESULT:|FAIL|SCRIPT ERROR|Parse Error" "$OUT" | head -10 | sed 's/^/    /'
done
shopt -u nullglob
[ -s "$SUMMARY" ] && cat "$SUMMARY"

echo "=== tail of all logs (last 8 lines each) ==="
for f in "$WORK"/*.log; do
  echo "--- $(basename "$f")"
  tail -8 "$f"
done
exit $FAIL
