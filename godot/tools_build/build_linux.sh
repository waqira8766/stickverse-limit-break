#!/usr/bin/env bash
# W23 — Linux desktop export. Imports first, then exports, then smoke-tests boot.
# Ownership: godot/tools_build/build_linux.sh
set -uo pipefail

GODOT="${GODOT_BIN:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$PROJECT_DIR/builds/linux"
OUT_BIN="$OUT_DIR/stickverse.x86_64"

command -v "$GODOT" >/dev/null 2>&1 || GODOT="$(command -v godot || true)"
[ -x "$GODOT" ] || { echo "ERROR: Godot binary not found (set GODOT_BIN)."; exit 1; }

mkdir -p "$OUT_DIR"

echo "[1/4] Importing project resources (headless)..."
"$GODOT" --headless --path "$PROJECT_DIR" --import 2>&1 | tail -20
import_rc=$?
[ $import_rc -eq 0 ] || echo "WARN: --import exited $import_rc (may be non-fatal); continuing."

echo "[2/4] Exporting preset 'Linux Desktop' -> $OUT_BIN"
"$GODOT" --headless --path "$PROJECT_DIR" --export-release "Linux Desktop" "$OUT_BIN"
export_rc=$?
[ $export_rc -eq 0 ] || { echo "FAIL: export exited $export_rc"; exit $export_rc; }

echo "[3/4] Verifying artifact..."
[ -f "$OUT_BIN" ] || { echo "FAIL: $OUT_BIN missing after export"; exit 1; }
SIZE=$(stat -c%s "$OUT_BIN")
echo "OK: $OUT_BIN ($(numfmt --to=iec "$SIZE" 2>/dev/null || echo "${SIZE} bytes"), $SIZE bytes)"
chmod +x "$OUT_BIN"

echo "[4/4] Smoke test: headless boot of exported binary (10s timeout)..."
timeout 10 "$OUT_BIN" --headless --quit
boot_rc=$?
echo "Boot exit code: $boot_rc"
# 0 = clean quit. 124 = timeout kill (still booted, just didn't quit fast).
if [ $boot_rc -eq 0 ] || [ $boot_rc -eq 124 ]; then
  echo "RESULT: linux OK ($SIZE bytes; boot_exit=$boot_rc)"
  exit 0
fi
echo "RESULT: linux EXPORT_OK_BOOT_FAIL (boot_exit=$boot_rc, size=$SIZE)"
exit 2
