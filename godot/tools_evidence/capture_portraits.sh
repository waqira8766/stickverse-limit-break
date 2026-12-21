#!/usr/bin/env bash
# capture_portraits.sh [fighter_id ...]
# Renders select-card + hero portraits for all 25 roster fighters via
# portrait_gen.gd under xvfb (GL Compatibility needs a rasterizer; headless
# cannot produce pixels). Writes godot/assets/portraits/<id>_<angle>.png and
# prints a summary. Nonzero exit only if zero PNGs were produced.
set -u
GODOT=${GODOT:-/tmp/opencode/godot-dl/Godot_v4.8-stable_linux.x86_64}
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$REPO_DIR/assets/portraits"
MANIFEST="$REPO_DIR/data/roster_manifest.json"

mkdir -p "$OUT_DIR"

# Roster ids: manifest first, hard-coded fallback keeps the script usable
# before data lands.
if [ -f "$MANIFEST" ]; then
  IDS=$(python3 -c "
import json,sys
d=json.load(open('$MANIFEST'))
print(','.join(f['id'] for f in d['fighters']))" 2>/dev/null)
fi
if [ -z "${IDS:-}" ]; then
  IDS="goku,vegeta,broly,gohan,frieza,luffy,zoro,sanji,shanks,law,naruto,sasuke,madara,kakashi,obito,jotaro,dio,giorno,josuke,diavolo,ichigo,aizen,kenpachi,byakuya,yamamoto"
fi
if [ "$#" -gt 0 ]; then
  IDS="$*"
fi

# Clean previous run so the summary reflects this capture only.
rm -f "$OUT_DIR"/*.png

WORK=$(mktemp -d /tmp/opencode/capture_portraits.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

cd "$REPO_DIR"
xvfb-run -a "$GODOT" --path "$REPO_DIR" \
  --script res://scripts/render_ext/portrait_gen.gd \
  -- "--fighters=$IDS" > "$WORK/godot.log" 2>&1
RC=$?

echo "--- portrait_gen log tail ---"
tail -8 "$WORK/godot.log"

COUNT=$(find "$OUT_DIR" -maxdepth 1 -name '*.png' | wc -l)
TOTAL=$(du -ch "$OUT_DIR"/*.png 2>/dev/null | tail -1 | cut -f1)

# Fighters that fell back to placeholder (from generator report line).
PLACEHOLDERS=$(grep -c 'portrait_gen: done .* (placeholder)' "$WORK/godot.log" || true)
RIGS=$(grep -c 'portrait_gen: done .* (rig)' "$WORK/godot.log" || true)

echo "--- summary ---"
echo "fighters requested : $(echo "$IDS" | tr ',' '\n' | wc -l)"
echo "pngs produced      : $COUNT"
echo "total size         : ${TOTAL:-0}"
echo "rig-built          : $RIGS"
echo "placeholder-built  : $PLACEHOLDERS"
echo "godot exit code    : $RC"
ls -l "$OUT_DIR" | head -6
echo "... (full listing in $OUT_DIR)"

[ "$COUNT" -eq 0 ] && exit 1
exit 0
