#!/usr/bin/env bash
# W23 — Web (wasm, GL Compatibility, single-threaded) export + local serve check.
# Ownership: godot/tools_build/build_web.sh
set -uo pipefail

GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/builds/web"
PORT="${WEB_PORT:-8417}"

command -v "$GODOT" >/dev/null 2>&1 || GODOT="$(command -v godot || true)"
[ -x "$GODOT" ] || { echo "ERROR: Godot binary not found (set GODOT_BIN)."; exit 1; }

mkdir -p "$OUT_DIR"

echo "[1/4] Exporting preset 'Web' -> $OUT_DIR/index.html"
"$GODOT" --headless --path "$PROJECT_DIR" --export-release "Web" "$OUT_DIR/index.html"
export_rc=$?
[ $export_rc -eq 0 ] || { echo "FAIL: export exited $export_rc"; exit $export_rc; }

echo "[2/4] Verifying artifacts..."
MISSING=0
# Godot 4.8 names sidecar files after the export filename (index.html -> index.wasm/index.pck).
for f in index.html index.wasm index.pck; do
  if [ -f "$OUT_DIR/$f" ]; then
    echo "OK: $OUT_DIR/$f ($(stat -c%s "$OUT_DIR/$f") bytes)"
  else
    echo "MISSING: $OUT_DIR/$f"
    MISSING=1
  fi
done
TOTAL=$(du -sb "$OUT_DIR" | cut -f1)
echo "Total web bundle: $TOTAL bytes ($(numfmt --to=iec "$TOTAL" 2>/dev/null))"
[ $MISSING -eq 0 ] || { echo "FAIL: expected files missing (naming may differ — see listing above)"; ls -la "$OUT_DIR"; exit 1; }

echo "[3/4] Serving $OUT_DIR on :$PORT and curling index.html..."
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$OUT_DIR" >/dev/null 2>&1 &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null' EXIT
for i in $(seq 1 20); do curl -s -o /dev/null "http://127.0.0.1:$PORT/" && break; sleep 0.25; done

echo "[4/4] curl index.html..."
HTTP_CODE=$(curl -s -o /tmp/opencode/w23_web_index.html -w "%{http_code}" "http://127.0.0.1:$PORT/index.html")
echo "HTTP status: $HTTP_CODE"
if [ "$HTTP_CODE" = "200" ]; then
  echo "RESULT: web OK ($TOTAL bytes; http=$HTTP_CODE)"
  exit 0
fi
echo "RESULT: web SERVE_FAIL (http=$HTTP_CODE)"
exit 3
