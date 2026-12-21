#!/usr/bin/env bash
# run_all.sh — consolidated test runner for the Godot rebuild.
# Discovers every SceneTree test (grep "extends SceneTree"), runs each under a
# timeout, parses its "RESULT: X/Y passed (Z skipped)" line, prints one table
# and writes godot/docs/TEST_REPORT.md.
#
# Usage:
#   run_all.sh            # reporting mode: always exits 0 (safe mid-development)
#   run_all.sh --strict   # CI mode: exits nonzero if any suite failed/crashed
#
# RESULT contract (see docs/TESTING.md):
#   RESULT: <passed>/<total> passed
#   RESULT: <passed>/<total> passed (<skipped> skipped)
#   RESULT: <passed>/<total> passed, <skipped> skipped
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
TIMEOUT_SECS=${TIMEOUT_SECS:-120}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCS_DIR="$REPO_DIR/docs"
REPORT="$DOCS_DIR/TEST_REPORT.md"
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1
cd "$REPO_DIR"
mkdir -p "$DOCS_DIR" /tmp/opencode

# --- discover SceneTree test suites (godot/tests + godot/scripts/**) ---
mapfile -t SUITES < <(find "$REPO_DIR/tests" "$REPO_DIR/scripts" -name '*_test.gd' -type f 2>/dev/null | sort -u)
for f in "${SUITES[@]}"; do
  grep -q "extends SceneTree" "$f" && SUITES+=("$f")
done

# --- import once so res:// caches are fresh ---
IMPORT_LOG=$(mktemp /tmp/opencode/run_all_import.XXXX.log)
xvfb-run -a "$GODOT" --headless --path "$REPO_DIR" --import > "$IMPORT_LOG" 2>&1
IMPORT_RC=$?

GODOT_VER=$("$GODOT" --version 2>/dev/null | tail -1)
STAMP="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"

# --- run each suite; never abort on failure ---
OUT_LOG=$(mktemp /tmp/opencode/run_all_out.XXXX.log)
: > "$OUT_LOG"
ROWS=()
TOTAL_P=0; TOTAL_F=0; TOTAL_S=0; FAILED_SUITES=0; CRASHED=0
for t in "${SUITES[@]}"; do
  rel=${t#"$REPO_DIR"/}
  name=$(basename "$t" .gd)
  LOG=$(mktemp /tmp/opencode/run_all_"$name".XXXX.log)
  START=$(date +%s)
  timeout "$TIMEOUT_SECS" "$GODOT" --headless --path "$REPO_DIR" -s "$rel" > "$LOG" 2>&1
  RC=$?
  END=$(date +%s)
  DUR=$((END - START))
  LINE=$(grep -m1 "RESULT:" "$LOG" || true)
  if [ $RC -eq 124 ]; then
    ROWS+=("$name|0|0|0|$RC|${DUR}s|CRASH (timeout)")
    CRASHED=$((CRASHED + 1)); FAILED_SUITES=$((FAILED_SUITES + 1))
  elif [ -z "$LINE" ]; then
    ROWS+=("$name|0|0|0|$RC|${DUR}s|CRASH (no RESULT line)")
    CRASHED=$((CRASHED + 1)); FAILED_SUITES=$((FAILED_SUITES + 1))
  else
    # RESULT: P/T passed [(S skipped)] or RESULT: P/T passed, S skipped
    COUNTS=$(echo "$LINE" | sed -E 's/.*RESULT:[[:space:]]*([0-9]+)\/([0-9]+)[^0-9]*([0-9]+)?.*/\1 \2 \3/')
    P=$(echo "$COUNTS" | awk '{print $1}')
    T=$(echo "$COUNTS" | awk '{print $2}')
    S=$(echo "$COUNTS" | awk '{print ($3==""?0:$3)}')
    [ -z "$S" ] && S=0
    F=$((T - P - S)); [ $F -lt 0 ] && F=0
    TOTAL_P=$((TOTAL_P + P)); TOTAL_F=$((TOTAL_F + F)); TOTAL_S=$((TOTAL_S + S))
    STATUS=ok; [ $F -gt 0 ] && { STATUS=fail; FAILED_SUITES=$((FAILED_SUITES + 1)); }
    ROWS+=("$name|$P|$F|$S|$RC|${DUR}s|$STATUS")
  fi
  # keep tail of every suite log for the report
  { echo "### $name (exit $RC)"; echo '```'; tail -15 "$LOG"; echo '```'; } >> "$OUT_LOG"
  rm -f "$LOG"
done

# --- print consolidated table ---
echo "suite | passed | failed | skipped | exit | duration"
echo "--- | --- | --- | --- | --- | ---"
for r in "${ROWS[@]}"; do IFS='|' read -r n p f s rc d st <<< "$r"; echo "$n | $p | $f | $s | $rc | $d ($st)"; done
echo "TOTAL | $TOTAL_P | $TOTAL_F | $TOTAL_S | | ${#SUITES[@]} suites, $CRASHED crashed"

# --- write TEST_REPORT.md ---
{
  echo "# Test Report"
  echo
  echo "- Generated: $STAMP"
  echo "- Godot: ${GODOT_VER:-unknown}"
  echo "- Import step exit: $IMPORT_RC"
  echo "- Suites: ${#SUITES[@]}  Passed: $TOTAL_P  Failed: $TOTAL_F  Skipped: $TOTAL_S  Crashed: $CRASHED"
  echo
  echo "| suite | passed | failed | skipped | exit | duration |"
  echo "| --- | --- | --- | --- | --- | --- |"
  for r in "${ROWS[@]}"; do IFS='|' read -r n p f s rc d st <<< "$r"; echo "| $n | $p | $f | $s | $rc | $d ($st) |"; done
  echo
  echo "## Suite output tails"
  cat "$OUT_LOG"
} > "$REPORT"
rm -f "$OUT_LOG" "$IMPORT_LOG"
echo "Report written to godot/docs/TEST_REPORT.md"

[ $STRICT -eq 1 ] && [ $FAILED_SUITES -gt 0 ] && exit 1
exit 0
