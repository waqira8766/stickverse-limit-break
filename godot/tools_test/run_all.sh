#!/usr/bin/env bash
# run_all.sh — consolidated test runner for the Godot 4.8 project.
# Discovers tests/run_tests.gd plus every SceneTree test (`extends SceneTree`)
# under godot/tests and godot/scripts/**, runs each under a timeout, parses its
# "RESULT: X/Y passed" line, prints one table, and writes godot/docs/TEST_REPORT.md.
#
# Usage:
#   run_all.sh            # reporting mode: always exits 0 (safe mid-development)
#   run_all.sh --strict   # CI mode: exits nonzero if any suite failed/crashed/errored
#
# RESULT contract (see docs/TESTING.md):
#   RESULT: <passed>/<total> passed
#   RESULT: <passed>/<total> passed (<skipped> skipped)
#   RESULT: <passed>/<total> passed, <skipped> skipped
set -u

GODOT_BIN="${GODOT_BIN:-${GODOT:-$(command -v godot || true)}}"
TIMEOUT_SECS=${TIMEOUT_SECS:-120}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCS_DIR="$REPO_DIR/docs"
REPORT="$DOCS_DIR/TEST_REPORT.md"
TMP_ROOT="${TMPDIR:-/tmp}/stickverse"
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1

if [ -z "$GODOT_BIN" ] || [ ! -x "$GODOT_BIN" ]; then
  echo "ERROR: Godot binary not found. Set GODOT_BIN=/path/to/godot (or add godot to PATH)." >&2
  exit 2
fi

cd "$REPO_DIR"
mkdir -p "$DOCS_DIR" "$TMP_ROOT"

WORK="$(mktemp -d "$TMP_ROOT/run_all.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# --- discover SceneTree test suites (run_tests.gd + godot/tests + godot/scripts/**) ---
mapfile -t CANDIDATES < <(find "$REPO_DIR/tests" "$REPO_DIR/scripts" -name '*_test.gd' -type f 2>/dev/null | sort -u)
FILTERED=()
if [ -f "$REPO_DIR/tests/run_tests.gd" ]; then
  FILTERED+=("$REPO_DIR/tests/run_tests.gd")
fi
for f in "${CANDIDATES[@]}"; do
  [ -e "$f" ] || continue
  if grep -q '^extends SceneTree' "$f"; then
    FILTERED+=("$f")
  fi
done

# --- import once headlessly so res:// caches are fresh ---
IMPORT_LOG="$WORK/import.log"
"$GODOT_BIN" --headless --path "$REPO_DIR" --import > "$IMPORT_LOG" 2>&1
IMPORT_RC=$?

GODOT_VER=$("$GODOT_BIN" --version 2>/dev/null | tail -1)
STAMP="$(date -u '+%Y-%m-%d %H:%M:%S UTC')"

# --- run each suite; never abort on failure ---
OUT_LOG="$WORK/out.log"
: > "$OUT_LOG"
ROWS=()
TOTAL_P=0; TOTAL_F=0; TOTAL_S=0; FAILED_SUITES=0; CRASHED=0
for t in "${FILTERED[@]}"; do
  rel=${t#"$REPO_DIR"/}
  name=$(basename "$t" .gd)
  LOG="$WORK/${name}.log"
  START=$(date +%s)
  timeout "$TIMEOUT_SECS" "$GODOT_BIN" --headless --path "$REPO_DIR" -s "$rel" > "$LOG" 2>&1
  RC=$?
  END=$(date +%s)
  DUR=$((END - START))
  LINE=$(grep -m1 "RESULT:" "$LOG" || true)
  HAS_ERR=0
  if grep -qE "SCRIPT ERROR|Parse Error" "$LOG"; then
    HAS_ERR=1
  fi

  if [ $RC -eq 124 ]; then
    ROWS+=("$name|0|0|0|$RC|${DUR}s|FAIL (timeout)")
    CRASHED=$((CRASHED + 1)); FAILED_SUITES=$((FAILED_SUITES + 1))
  elif [ $RC -ne 0 ] || [ $HAS_ERR -eq 1 ]; then
    STATUS="FAIL (exit $RC)"
    [ $HAS_ERR -eq 1 ] && STATUS="FAIL (script/parse error, exit $RC)"
    if [ -n "$LINE" ]; then
      COUNTS=$(echo "$LINE" | sed -E 's/.*RESULT:[[:space:]]*([0-9]+)\/([0-9]+)[^0-9]*([0-9]+)?.*/\1 \2 \3/')
      P=$(echo "$COUNTS" | awk '{print $1}')
      T=$(echo "$COUNTS" | awk '{print $2}')
      S=$(echo "$COUNTS" | awk '{print ($3==""?0:$3)}')
      [ -z "$P" ] && P=0
      [ -z "$T" ] && T=0
      [ -z "$S" ] && S=0
      F=$((T - P - S)); [ $F -lt 0 ] && F=0
      TOTAL_P=$((TOTAL_P + P)); TOTAL_F=$((TOTAL_F + F)); TOTAL_S=$((TOTAL_S + S))
      ROWS+=("$name|$P|$F|$S|$RC|${DUR}s|$STATUS")
    else
      ROWS+=("$name|0|0|0|$RC|${DUR}s|$STATUS")
      CRASHED=$((CRASHED + 1))
    fi
    FAILED_SUITES=$((FAILED_SUITES + 1))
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
done

# --- print consolidated table ---
echo "suite | passed | failed | skipped | exit | duration"
echo "--- | --- | --- | --- | --- | ---"
for r in "${ROWS[@]}"; do IFS='|' read -r n p f s rc d st <<< "$r"; echo "$n | $p | $f | $s | $rc | $d ($st)"; done
echo "TOTAL | $TOTAL_P | $TOTAL_F | $TOTAL_S | | ${#FILTERED[@]} suites, $CRASHED crashed"

# --- write TEST_REPORT.md ---
{
  echo "# Test Report"
  echo
  echo "- Generated: $STAMP"
  echo "- Godot: ${GODOT_VER:-unknown}"
  echo "- Import step exit: $IMPORT_RC"
  echo "- Suites: ${#FILTERED[@]}  Passed: $TOTAL_P  Failed: $TOTAL_F  Skipped: $TOTAL_S  Crashed: $CRASHED"
  echo
  echo "| suite | passed | failed | skipped | exit | duration |"
  echo "| --- | --- | --- | --- | --- | --- |"
  for r in "${ROWS[@]}"; do IFS='|' read -r n p f s rc d st <<< "$r"; echo "| $n | $p | $f | $s | $rc | $d ($st) |"; done
  echo
  echo "## Suite output tails"
  cat "$OUT_LOG"
} > "$REPORT"
echo "Report written to godot/docs/TEST_REPORT.md"

[ $STRICT -eq 1 ] && [ $FAILED_SUITES -gt 0 ] && exit 1
exit 0
