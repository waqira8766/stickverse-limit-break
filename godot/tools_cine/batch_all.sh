#!/usr/bin/env bash
# W52: render a short cinematic for all 25 fighters (5 s @ 1280x720 each).
# Usage: batch_all.sh ; output in godot/cinematics_out/, summary table printed.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
OUT="$ROOT/cinematics_out"
mkdir -p "$OUT"

IDS=$(grep -o '"id"[[:space:]]*:[[:space:]]*"[^"]*"' "$ROOT/data/roster_manifest.json" \
	| sed 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)"/\1/')
COUNT=$(echo "$IDS" | wc -l)
echo "[batch] rendering $COUNT fighters (5s @ 1280x720)..."

printf "%-12s | %-9s | %-8s | %s\n" "id" "duration" "size" "ok"
printf -- "-------------------------------\n"
OK=0; FAIL=0
for id in $IDS; do
	LOG="$OUT/$id.log"
	if bash "$HERE/render_cinematic.sh" "$id" "$OUT/$id.mp4" --fps 60 --res 1280x720 >"$LOG" 2>&1; then
		DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT/$id.mp4")
		SIZE=$(du -h "$OUT/$id.mp4" | cut -f1)
		printf "%-12s | %-9s | %-8s | %s\n" "$id" "${DUR}s" "$SIZE" "ok"
		OK=$((OK+1))
	else
		printf "%-12s | %-9s | %-8s | %s\n" "$id" "-" "-" "FAIL (see $LOG)"
		FAIL=$((FAIL+1))
	fi
done
printf -- "-------------------------------\n"
echo "[batch] ok=$OK fail=$FAIL out=$OUT"
[[ "$FAIL" == 0 ]]
