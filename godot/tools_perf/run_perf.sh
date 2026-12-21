#!/usr/bin/env bash
# run_perf.sh — headless-ish soak + budget gate for the Godot rebuild.
# Ownership: godot/tools_perf/run_perf.sh
#
# Usage: ./run_perf.sh [quick|standard|deep] [--mobile]
#   quick=5s, standard=30s (default), deep=120s.
# Runs soak_test.gd under xvfb-run (compatibility renderer, software GL on
# machines without a GPU). Prints a summary table with PASS/FAIL against
# budgets and exits nonzero on any FAIL.
#
# NOTE: software GL (llvmpipe) inflates frame times; fps checks are advisory
# there. See godot/docs/PERFORMANCE.md.
set -u

GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

MODE="standard"
EXTRA_ARGS=()
for a in "$@"; do
  case "$a" in
    quick) MODE="quick" ;;
    standard) MODE="standard" ;;
    deep) MODE="deep" ;;
    --mobile) EXTRA_ARGS+=("--draw-max-mobile") ;;
    *) echo "unknown arg: $a"; exit 2 ;;
  esac
done

case "$MODE" in
  quick) SECONDS_=5 ;;
  standard) SECONDS_=30 ;;
  deep) SECONDS_=120 ;;
esac

# Software GL (llvmpipe) cannot hit 60 fps; override for CI runs, e.g.
#   FPS_MIN=10 ./run_perf.sh quick
FPS_MIN_FLAG=()
if [ -n "${FPS_MIN:-}" ]; then FPS_MIN_FLAG=(--fps-min="$FPS_MIN"); fi

[ -x "$GODOT" ] || { echo "ERROR: Godot binary not found (set GODOT_BIN)."; exit 2; }

echo "=== soak ($MODE, ${SECONDS_}s) under xvfb-run ==="
LOG=$(mktemp /tmp/opencode/run_perf.XXXXXX.log)
xvfb-run -a "$GODOT" --path "$REPO_DIR" \
  --rendering-method gl_compatibility --rendering-driver opengl3 \
  -s tools_perf/soak_test.gd -- --seconds="$SECONDS_" "${FPS_MIN_FLAG[@]}" "${EXTRA_ARGS[@]}" 2>&1 | tee "$LOG"
RC=${PIPESTATUS[0]}

echo
if grep -q "SOAK_PASS" "$LOG"; then
  echo "run_perf: PASS"
elif grep -q "SOAK_FAIL" "$LOG"; then
  echo "run_perf: FAIL (see CHECK table above)"
else
  echo "run_perf: INCONCLUSIVE (no verdict line; script error?)"
  RC=1
fi
exit "$RC"
